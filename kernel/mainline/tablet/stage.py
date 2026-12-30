#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Stage a pinned ML1 build beside LPAT31. Never write the ESP, arm or reboot."""
import argparse
from contextlib import contextmanager, ExitStack
import fcntl
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
ARCH = ROOT / "arch"
TOOLS = ROOT / "tools"


def guarded_dir(path):
    if path.resolve(strict=True) != path:
        raise ValueError(f"unexpected link: {path}")
    for directory in (path, *path.parents):
        info = directory.stat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid or info.st_mode & 0o022:
            raise ValueError(f"untrusted parent: {directory}")


def trusted_tools():
    # Run only from a trusted root-owned checkout, never from the uploaded ZIP.
    for tree in (ROOT, ARCH, ROOT / "tablet", TOOLS):
        guarded_dir(tree)
    for path in (ROOT / "tablet/stage.py", ARCH / "verify-lab.py", ARCH / "verify-pair.py",
                 ARCH / "test-pci.py", ARCH / "pci-aliases.txt", TOOLS / "preflight.sh",
                 TOOLS / "menu.py", TOOLS / "modules.py"):
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_uid or info.st_mode & 0o022:
            raise ValueError(f"untrusted file: {path}")


if __name__ == "__main__" and os.geteuid() == 0:
    try:
        trusted_tools()
    except (OSError, ValueError) as err:
        sys.exit(f"ML1 staging refused: {err}")

VERIFY = runpy.run_path(str(ARCH / "verify-lab.py"))
digest = VERIFY["digest"]
require = VERIFY["require"]
REL = VERIFY["REL"]
STABLE = VERIFY["STABLE"]
KERNEL = Path("/var/lib/mipad2-kernel")
MODULES = Path("/usr/lib/modules")
GRUB = Path("/boot/grub")
DISK = "/dev/mmcblk0p2"
IMAGES = ("vmlinuz", "initramfs-serial.img")
BOOT = Path("/proc/sys/kernel/random/boot_id")
# Same signed kernel and modules. Both complete ZIPs were independently verified.
RUNS = {"52641390153": VERIFY["PIN"],
        "52643884653": "9882e9a15bd2baa9526e7dac0d7ae2fb19b30c556c49bfe1fed3079296e19069"}


def run(*argv, timeout=90):
    return subprocess.check_output(argv, text=True, timeout=timeout)


def snapshot():
    files = [GRUB / name for name in ("custom.cfg", "grub.cfg", "grubenv")]
    files.extend(KERNEL / STABLE / name for name in IMAGES)
    for path in files:
        require(stat.S_ISREG(path.lstat().st_mode), f"bad baseline file: {path}")
    return {str(path): digest(path) for path in files}


def preflight(boot, inspect):
    if inspect:
        # Existing slots must never pass the write-mode preflight. Reconstruct the
        # expected bytes instead; do not claim a direct disk or bootability check.
        require(Path("/sys/class/dmi/id/sys_vendor").read_text().strip() == "Xiaomi Inc"
                and Path("/sys/class/dmi/id/product_name").read_text().strip() == "Mipad2",
                "wrong board")
        require(BOOT.read_text().strip() == boot and run("uname", "-r").strip() == STABLE,
                "not the inspected LPAT31 boot")
        require(run("findmnt", "-rn", "-o", "SOURCE,FSTYPE", "--mountpoint", "/").strip()
                == "/dev/mmcblk0p2[/@] btrfs", "unexpected root")
        require(run("findmnt", "-rn", "-o", "SOURCE,FSTYPE", "--mountpoint", "/boot").strip()
                == "/dev/mmcblk0p1 vfat", "unexpected ESP")
        root_id = run("findmnt", "-rn", "-o", "UUID", "--mountpoint", "/").strip()
        for directory in (MODULES / REL, KERNEL / REL):
            guarded_dir(directory)
    else:
        result = run("bash", TOOLS / "preflight.sh", timeout=120).splitlines()
        require("ML1_READ_ONLY_PREFLIGHT=pass" in result and
                "ML1_PREFLIGHT_BOOT_ID=" + boot in result, "not the inspected LPAT31 boot")
        root_id, = [line.split("=", 1)[1] for line in result if line.startswith("ML1_PREFLIGHT_ROOT_UUID=")]
    settings = run("grub-editenv", GRUB / "grubenv", "list").splitlines()
    require(sorted(settings) == ["next_entry=", "saved_entry=mipad2-7215-lpat31-once"],
            "unexpected GRUB environment")
    for path in (GRUB / "grub.cfg", GRUB / "custom.cfg"):
        require(not re.search(r"mipad2-(?:7215-r(?:36|9\d|\d{3,})|740-[\w-]+)-once", path.read_text()),
                "conflicting trial menu")
    return root_id


def fresh(boot, state):
    require(BOOT.read_text().strip() == boot and run("uname", "-r").strip() == STABLE,
            "boot changed")
    require(snapshot() == state, "LPAT31 or boot configuration changed")
    require(shutil.disk_usage("/").free > 512 << 20, "insufficient free root space")
    require(not os.path.lexists("/var/lib/pacman/db.lck"), "pacman active")
    for name, value in (("udc/dwc3.0.auto/state", "configured"),
                        ("power_supply/bq25890-charger-0/online", "1"), ("rtc/rtc0/wakealarm", "")):
        require((Path("/sys/class") / name).read_text().strip() == value, f"changed: {name}")
    require(50 <= int(Path("/sys/class/power_supply/bq27520-0/capacity").read_text()) <= 100,
            "invalid or low battery")
    for unit in ("serial-getty@ttyGS0.service", "mipad2-test-no-idle.service"):
        run("systemctl", "is-active", "--quiet", unit)


@contextmanager
def direct_disk():
    # A buffered read of the live block device can return stale Btrfs metadata.
    loop = run("losetup", "--find", "--show", "--read-only", "--direct-io=on", DISK).strip()
    require(re.fullmatch(r"/dev/loop[0-9]+", loop), "unexpected loop device")
    try:
        require(run("losetup", "-n", "--raw", "-O", "BACK-FILE,RO,DIO", loop).split()
                == [DISK, "1", "1"], "not a read-only direct loop")
        yield loop
    finally:
        require(run("losetup", "-n", "--raw", "-O", "BACK-FILE", loop).strip() == DISK,
                "loop backing changed; not detaching")
        run("losetup", "--detach", loop)


def create_tree(stack, src, dst):
    # mkdir and xb are exclusive, and no path that predates this call is removed.
    # Undo only individual created inodes, not a recursive delete of a shared path.
    def remember(path, directory=False):
        identity = path.lstat()

        def undo():
            if os.path.samestat(identity, path.lstat()):
                path.rmdir() if directory else path.unlink()
            else:
                raise RuntimeError(f"refusing cleanup of replaced path: {path}")
        stack.callback(undo)

    dst.mkdir(mode=0o700)
    remember(dst, True)
    for source in sorted(src.rglob("*")):
        target = dst / source.relative_to(src)
        require(not source.is_symlink(), "unexpected link in staged tree")
        if source.is_dir():
            target.mkdir()
            remember(target, True)
            target.chmod(0o755)
        else:
            require(source.is_file(), "unexpected special file")
            with source.open("rb") as inp, target.open("xb") as out:
                remember(target)
                shutil.copyfileobj(inp, out)
            target.chmod(0o644)


def prepare(tmp, source, run_id, root_id, boot, state):
    lab = tmp / "lab"
    # Verify and unpack a private copy; never reopen an untrusted upload.
    trusted = tmp / "input.zip"
    info = source.stat()
    require(stat.S_ISREG(info.st_mode) and info.st_size <= 64 << 20, "bad upload size or type")
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    with os.fdopen(os.open(source, flags), "rb") as upload, trusted.open("xb") as private:
        require(os.path.samestat(info, os.fstat(upload.fileno())), "upload changed")
        private.write(upload.read(info.st_size))
    VERIFY["unpack"](trusted, RUNS[run_id], lab)
    trusted.unlink()
    art, = lab.glob("package.*/artifacts")
    archive = VERIFY["verify_evidence"](lab, art)
    stage = tmp / "verified"
    VERIFY["verify_modules"](art, archive, stage)
    mods = stage / "lib/modules" / REL
    candidate = tmp / "kernel"
    candidate.mkdir()
    for name in IMAGES:
        shutil.copyfile(lab / "arch/slot" / name, candidate / name)
    for name, target in ((f"config-{REL}", "config"), ("module-cert.der", "module-cert.der"),
                         ("modules.json", "modules.json")):
        shutil.copyfile(art / name, candidate / target)
    entry = run(sys.executable, "-I", "-B", TOOLS / "menu.py", GRUB / "custom.cfg", root_id)
    (candidate / "grub-entry.cfg").write_text(entry)
    combined = tmp / "combined.cfg"
    combined.write_text((GRUB / "custom.cfg").read_text() + "\n" + entry)
    run("grub-script-check", candidate / "grub-entry.cfg")
    run("grub-script-check", combined)
    receipt = dict(boot=boot, baseline=state, run=run_id, archive_sha256=RUNS[run_id],
                   release=REL, hardware_boot_verified=False,
                   slot={p.name: digest(p) for p in sorted(candidate.iterdir())},
                   modules={str(p.relative_to(mods)): digest(p) for p in sorted(mods.rglob("*")) if p.is_file()})
    (candidate / "receipt.json").write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
    shutil.rmtree(lab)  # release the private input copy before publication
    return candidate, mods


def check_tree(src, dst):
    expected = {p.relative_to(src) for p in src.rglob("*")}
    guarded_dir(dst)
    require({p.relative_to(dst) for p in dst.rglob("*")} == expected,
            f"unexpected or missing file: {dst}")
    for name in sorted(expected | {Path(".")}):
        path = dst / name
        info = path.lstat()
        directory = (src / name).is_dir()
        require(info.st_uid == 0 and info.st_gid == 0 and
                info.st_mode == (stat.S_IFDIR | 0o755 if directory else stat.S_IFREG | 0o644),
                f"bad file type, ownership or mode: {path}")
        if not directory:
            require(info.st_nlink == 1 and digest(path) == digest(src / name),
                    f"readback mismatch: {path}")


def publish(candidate, mods, boot, state):
    new = KERNEL / REL
    modules = MODULES / REL
    fresh(boot, state)
    with ExitStack() as rollback:
        create_tree(rollback, candidate, new)
        create_tree(rollback, mods, modules)
        for tree in (new, modules):
            run("sync", "-f", tree)
        run("btrfs", "filesystem", "sync", KERNEL)
        with direct_disk() as disk:
            for rel in (STABLE, REL):
                for name in IMAGES:
                    file = KERNEL / rel / name
                    run("grub-fstest", disk, "cmp", "/@" + str(file), file, timeout=35)
                    print("GRUB_DIRECT_READBACK=" + str(file))
        fresh(boot, state)
        for tree in (modules, new):
            tree.chmod(0o755)
            run("sync", "-f", tree)
        check_tree(candidate, new)
        check_tree(mods, modules)
        fresh(boot, state)
        receipt = digest(new / "receipt.json")
        rollback.pop_all()
    print(f"ML1_STAGE_RECEIPT_SHA256={receipt}\nML1_STAGED_WITHOUT_ARMING={REL}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--run", required=True, choices=RUNS)
    parser.add_argument("--boot", required=True, help="boot ID from read-only LPAT31 preflight")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--stage-only", action="store_true", help="write a new slot without arming")
    mode.add_argument("--inspect", action="store_true", help="compare an existing slot without installing")
    args = parser.parse_args()
    require(os.geteuid() == 0 and sys.flags.isolated, "use root and python3 -I -B")

    def interrupted(number, frame):
        raise InterruptedError(f"staging interrupted by signal {number}")

    for sig in (signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, interrupted)
    os.umask(0o077)
    os.environ.clear()
    os.environ.update(PATH="/usr/bin:/usr/sbin:/bin:/sbin", LC_ALL="C", TERM="dumb", HOME="/root")
    os.chdir("/")
    require(args.archive.is_absolute() and args.archive.is_file() and not args.archive.is_symlink(),
            "need an absolute archive path")
    require(str(uuid.UUID(args.boot)) == args.boot, "invalid boot ID")
    for path in (KERNEL / STABLE, MODULES, GRUB, Path("/run")):
        guarded_dir(path)
    # The FDs are never passed on to child processes. Use the existing R36..R94 lock.
    lock = Path("/run/lock/mipad2-r36-stage.lock")
    require(lock.parent.resolve(strict=True) == lock.parent and lock.parent.stat().st_uid == 0,
            "unsafe lock directory")
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    if args.stage_only:
        flags |= os.O_CREAT
    with os.fdopen(os.open(lock, flags, 0o600), "rb") as handle:
        info = os.fstat(handle.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_uid == 0 and info.st_nlink == 1, "unsafe lock")
        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        root_id = preflight(args.boot, args.inspect)
        state = snapshot()
        # Keep the second LPAT31 preflight independent of our /run usage.
        shm = Path("/dev/shm")
        require(shm.resolve(strict=True) == shm and shm.stat().st_uid == 0 and
                shm.stat().st_mode & stat.S_ISVTX and
                run("findmnt", "-rn", "-o", "FSTYPE", "--mountpoint", shm).strip() == "tmpfs",
                "need sticky tmpfs /dev/shm")
        require(shutil.disk_usage(shm).free > 192 << 20, "insufficient /dev/shm space")
        with tempfile.TemporaryDirectory(prefix="ml1-stage-", dir=shm) as folder:
            os.environ["TMPDIR"] = folder
            tempfile.tempdir = folder
            candidate, mods = prepare(Path(folder), args.archive, args.run, root_id, args.boot, state)
            if args.inspect:
                check_tree(candidate, KERNEL / REL)
                check_tree(mods, MODULES / REL)
                require(preflight(args.boot, True) == root_id and snapshot() == state,
                        "baseline changed while inspecting")
                print("ML1_STAGE_RECEIPT_SHA256=" + digest(candidate / "receipt.json"))
                print("ML1_FILES_MATCH (not a direct disk or physical boot test)")
            else:
                require(preflight(args.boot, False) == root_id, "root UUID changed")
                publish(candidate, mods, args.boot, state)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as err:
        sys.exit(f"ML1 staging refused: {err}")
