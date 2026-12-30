#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Select or withdraw one explicitly identified ML1 console trial. Never reboot here."""
import argparse
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import stat
import subprocess
import sys
import tempfile
import uuid

HERE = Path(__file__).resolve().parent
GRUB = Path("/boot/grub")
KERNEL = Path("/var/lib/mipad2-kernel")
STABLE = "7.2.15-mipad2-integrated-lpat31"
REL = "7.4.0-mipad2-ml1"
ENTRY = "mipad2-740-ml1-once"
NAME = "mipad2-ml1-console-return"
BOOT = Path("/proc/sys/kernel/random/boot_id")
# This tablet, not the separately rebuilt cloud LPAT31. Fail on layout changes.
ORIGINAL = {
    GRUB / "grub.cfg": "882fc090bba9f7cae90eec241d92047139597a40ec25e6056b3314085eb13ec0",
    GRUB / "custom.cfg": "e3fb68fc92016e1d1d56d1ccd9fb07738daecfab5500c9b4bfbd103fbd4a230a",
    GRUB / "grubenv": "cd98b4db18991cc4765b2cb32c9490f02892e53091edc857a4fe2600223f299c",
    KERNEL / STABLE / "vmlinuz": "6f2bbfa017fc12d783787b5a506f4ca45c08a86beada3ef64a76da3eb8fb5fc5",
}
ARMED = "41276d1d383c27048bb6f9bbf5e5f10587c9ec106b25fbb6ec7aa078d050d902"
ENV = GRUB / "grubenv"
MENU = GRUB / "custom.cfg"
UNITS = Path("/etc/systemd/system")
HELPER = Path("/usr/local/libexec") / NAME


def check(ok, why):
    if not ok:
        raise ValueError(why)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def regular(path):
    info = path.lstat()
    check(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == 0
          and not info.st_mode & 0o022, f"untrusted file: {path}")
    return path.read_bytes()


def trust(path):
    for p in (path, *path.parents):
        st = p.lstat()
        check(stat.S_ISDIR(st.st_mode) and not st.st_uid and not st.st_mode & 0o022,
              f"unsafe directory: {p}")


def run(*argv):
    return subprocess.check_output(argv, text=True, timeout=90).strip()


def identity(boot):
    check(str(uuid.UUID(boot)) == boot == BOOT.read_text().strip(), "not the requested boot")
    check(run("uname", "-r") == STABLE, "only LPAT31 may manage a trial")
    check(Path("/sys/class/dmi/id/product_name").read_text().strip() == "Mipad2"
          and Path("/sys/class/dmi/id/sys_vendor").read_text().strip() == "Xiaomi Inc", "wrong tablet")
    for mount, expected in (("/", "/dev/mmcblk0p2[/@] btrfs"), ("/boot", "/dev/mmcblk0p1 vfat")):
        check(run("findmnt", "-rn", "-o", "SOURCE,FSTYPE", "--mountpoint", mount) == expected,
              f"wrong mount: {mount}")
    for path in (GRUB, KERNEL / STABLE, KERNEL / REL, UNITS, HELPER.parent):
        trust(path)


@contextmanager
def locked():
    parent = Path("/run/lock")
    check(parent.resolve(strict=True) == parent and parent.stat().st_uid == 0, "unsafe lock directory")
    flags = os.O_CREAT | os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    fd = os.open(parent / "mipad2-r36-stage.lock", flags, 0o600)
    with os.fdopen(fd, "rb") as handle:
        info = os.fstat(handle.fileno())
        check(stat.S_ISREG(info.st_mode) and not info.st_uid and info.st_nlink == 1, "unsafe lock")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def layout(receipt):
    raw = regular(KERNEL / REL / "receipt.json")
    check(digest(raw) == receipt, "receipt differs from original host record")
    report = json.loads(raw)
    original = report["boot"]
    check(str(uuid.UUID(original)) == original and report["release"] == REL, "invalid ML1 receipt")
    initrd = KERNEL / STABLE / "initramfs-serial.img"
    pins = {**ORIGINAL, initrd: report["baseline"][str(initrd)]}
    check(re.fullmatch(r"[0-9a-f]{64}", pins[initrd]), "invalid LPAT31 initramfs hash")
    check(report["baseline"] == {str(p): h for p, h in pins.items()}, "unrecognized LPAT31 baseline")
    for p, h in pins.items():
        if p not in (MENU, ENV):
            check(digest(regular(p)) == h, f"changed LPAT31 baseline: {p}")
    raw_menu = regular(MENU)
    base = raw_menu if digest(raw_menu) == ORIGINAL[MENU] else raw_menu.split(b"\n# ML1 console trial: ", 1)[0]
    check(digest(base) == ORIGINAL[MENU], "unrecognized menu prefix")
    root_id = run("findmnt", "-rn", "-o", "UUID", "--mountpoint", "/")
    entry = runpy.run_path(str(HERE.parent / "tools/menu.py"))["render"](base.decode(), root_id)
    check(digest(entry.encode()) == report["slot"]["grub-entry.cfg"], "wrong staged entry")
    templates = {p: regular(HERE / "console" / p.name).decode()
                 for p in (HELPER, UNITS / (NAME + ".service"), UNITS / (NAME + ".timer"))}
    full, files = render(base, entry, receipt, original, pins, templates)
    return original, base, full, files


def render(base, entry, receipt, original, pins, templates):
    """Same GRUB options, command-line check and pinned files in VM and physical trials."""
    flags = f" systemd.unit=multi-user.target systemd.wants={NAME}.timer ml1.trial={original}"
    check(entry.count(" module.sig_enforce=1\n") == 1, "unexpected kernel options")
    entry = entry.replace(" module.sig_enforce=1\n", " module.sig_enforce=1" + flags + "\n")
    full = base + f"\n# ML1 console trial: {receipt}\n{entry}".encode()
    cmdline = entry.splitlines()[3].strip().removeprefix("linux ").replace("($testroot)", "BOOT_IMAGE=(hd0,gpt2)")
    pins = {**pins, MENU: digest(full)}
    pins[KERNEL / REL / "receipt.json"] = receipt
    files = {}
    for target, text in templates.items():
        files[target] = (text.replace("@BOOT@", original).replace("@CMDLINE@", cmdline)
                         .replace("@PINS@", "\n".join(f"{h}  {p}" for p, h in pins.items())).encode())
    return full, files


def status(base, full, files):
    menu = regular(MENU)
    env = digest(regular(ENV))
    check(menu in (base, full) and env in (ORIGINAL[ENV], ARMED), "unrecognized GRUB state")
    present = [p for p in files if os.path.lexists(p)]
    for p in present:
        check(regular(p) == files[p], f"foreign return file: {p}")
    if env == ARMED:
        check(menu == full and len(present) == len(files), "incomplete armed state")
        return "armed"
    if menu == full:
        return "menu-only"
    return "partial" if present else "clean"


def replace(path, old, new):
    # Same-directory rename: never edit live grubenv or custom.cfg in place.
    fd, tmp = tempfile.mkstemp(prefix=".ml1-", dir=path.parent)
    tmp = Path(tmp)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(new)
            out.flush()
            os.fsync(out.fileno())
        check(regular(tmp) == new, "ESP temporary file readback failed")
        check(regular(path) == old, f"concurrent change: {path}")
        os.replace(tmp, path)
        run("sync", "-f", path)
        check(regular(path) == new, f"ESP readback failed: {path}")
    finally:
        tmp.unlink(missing_ok=True)


def withdraw(base, full, files):
    # Clear the one-shot before touching its entry or return units.
    if status(base, full, files) == "armed":
        replace(ENV, environment(True), environment(False))
    if status(base, full, files) == "menu-only":
        replace(MENU, full, base)
    for path, data in reversed(files.items()):
        if os.path.lexists(path):
            check(regular(path) == data, f"changed file: {path}")
            path.unlink()
            run("sync", "-f", path.parent)
    check(status(base, full, files) == "clean", "withdrawal incomplete")


def environment(arm):
    # Construct both exact 1024-byte environments with GRUB, outside the ESP.
    with tempfile.TemporaryDirectory(dir="/run") as work:
        tmp = Path(work) / "grubenv"
        run("grub-editenv", tmp, "create")
        run("grub-editenv", tmp, "set", "saved_entry=mipad2-7215-lpat31-once",
            "next_entry=" + (ENTRY if arm else ""))
        data = tmp.read_bytes()
        check(digest(data) == (ARMED if arm else ORIGINAL[ENV]), "unexpected GRUB encoding")
        return data


def check_units(installed):
    # Query the effective system search path, including transient units and generators.
    roots = {Path(s) for s in run("systemd-analyze", "unit-paths").splitlines()}
    check(UNITS in roots and all(p.is_absolute() for p in roots), "unknown systemd search path")
    for suffix in ("service", "timer"):
        name = NAME + "." + suffix
        prefixes = ["", NAME + ".", *(NAME[:i + 1] + "." for i, c in enumerate(NAME) if c == "-")]
        for root in roots:
            path = root / name
            if not installed or root != UNITS:
                check(not os.path.lexists(path), f"existing unit: {path}")
            for prefix in prefixes:
                override = root / (prefix + suffix + ".d")
                check(not os.path.lexists(override), f"systemd override: {override}")
        if not installed:
            check(run("systemctl", "show", "-p", "LoadState", "--value", name) == "not-found",
                  f"existing unit: {name}")


def safety(boot, stage, state, installed=False):
    identity(boot)
    stage["fresh"](boot, state)
    check(run("systemctl", "is-system-running") == "running", "system not ready")
    run("systemctl", "is-active", "--quiet", "mipad2-usb-serial.service")
    check(run("systemctl", "show", "-p", "ActiveState", "--value", "waydroid-container.service")
          == "inactive", "Waydroid active")
    secure, = Path("/sys/firmware/efi/efivars").glob("SecureBoot-*")
    data = secure.read_bytes()
    check(len(data) == 5 and data[-1] == 0, "unexpected Secure Boot state")
    check(shutil.disk_usage("/boot").free >= 4 << 20, "insufficient ESP space")
    check(not os.path.lexists("/run/systemd/shutdown/scheduled"), "shutdown already scheduled")
    check(os.access("/usr/lib/systemd/system-generators/systemd-debug-generator", os.X_OK),
          "missing systemd.wants generator")
    check_units(installed)
    apps = run("ps", "-u", "user", "-o", "comm=").splitlines()
    check(not any(re.fullmatch(r"brave|firefox|chromium|chrome|snapshot|mpv|qemu.*|libreoffice|"
                               r"soffice.bin|gedit|kate|code|foot|konsole|wezterm.*|wireshark", x.strip())
                  for x in apps), "foreground application")
    nodes = [*Path("/dev").glob("video*"), *Path("/dev").glob("media*")]
    if nodes:
        check(subprocess.run(["fuser", "-s", *nodes], timeout=10).returncode == 1, "camera busy")


def verify(args, stage, base, full, files):
    boot = args.boot
    root_id = stage["preflight"](boot, True)
    state = stage["snapshot"]()
    safety(boot, stage, state)
    shm = Path("/dev/shm")
    check(shm.resolve(strict=True) == shm and shm.stat().st_uid == 0 and shm.stat().st_mode & stat.S_ISVTX
          and run("findmnt", "-rn", "-o", "FSTYPE", "--mountpoint", shm) == "tmpfs"
          and shutil.disk_usage(shm).free > 192 << 20, "need sticky /dev/shm with 192 MiB free")
    with tempfile.TemporaryDirectory(dir=shm) as work:
        tmp = Path(work)
        tempfile.tempdir = work
        os.environ["TMPDIR"] = work
        candidate, modules = stage["prepare"](tmp, args.archive, args.run, root_id, boot, state)
        check(stage["digest"](candidate / "receipt.json") == args.receipt, "wrong rebuilt receipt")
        stage["check_tree"](candidate, KERNEL / REL)
        stage["check_tree"](modules, stage["MODULES"] / REL)
        (tmp / "console.cfg").write_bytes(full)
        run("grub-script-check", tmp / "console.cfg")
        run("grub-script-check", GRUB / "grub.cfg")
    run("btrfs", "filesystem", "sync", KERNEL)
    with stage["direct_disk"]() as disk:
        for rel in (STABLE, REL):
            for name in stage["IMAGES"]:
                path = KERNEL / rel / name
                run("grub-fstest", disk, "cmp", "/@" + str(path), path)
                print(f"ML1_TRIAL_DIRECT_READBACK={path}")
    safety(boot, stage, state)
    check(status(base, full, files) == "clean", "state changed")
    return state


def arm(args, stage, base, full, files):
    state = verify(args, stage, base, full, files)
    old, new = environment(False), environment(True)
    if args.verify:
        print("ML1_CONSOLE_PREPARED_NOT_ARMED")
        return
    # An interrupted arm must be inspected, not retried. No reboot command,
    # systemctl enable or permanent default change occurs in this transaction.
    for path, data in files.items():
        # Publish complete contents only; link cannot overwrite an existing file.
        fd, tmp = tempfile.mkstemp(prefix=".ml1-", dir=path.parent)
        try:
            with os.fdopen(fd, "wb") as out:
                out.write(data)
                out.flush()
                os.fsync(out.fileno())
            os.link(tmp, path)
        finally:
            os.unlink(tmp)
        run("sync", "-f", path)
        check(regular(path) == data, "unit readback failed")
    run("systemd-analyze", "verify", *list(files)[1:])
    stage["fresh"](args.boot, state)
    check(status(base, full, files) == "partial", "unexpected unit state")
    replace(MENU, base, full)
    state[str(MENU)] = digest(full)
    safety(args.boot, stage, state, installed=True)
    check(status(base, full, files) == "menu-only", "unexpected menu state")
    check(all(regular(p) == data for p, data in files.items()), "missing return guard")
    replace(ENV, old, new)
    state[str(ENV)] = ARMED
    stage["fresh"](args.boot, state)
    check(status(base, full, files) == "armed", "one-shot selection failed")
    print("ML1_CONSOLE_ARMED_NO_REBOOT")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--boot", required=True, help="current LPAT31 boot ID")
    parser.add_argument("--receipt", required=True, help="SHA256 recorded on the host at staging")
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--run")
    mode = parser.add_mutually_exclusive_group(required=True)
    for option in ("verify", "arm-once", "status", "withdraw"):
        mode.add_argument("--" + option, action="store_true")
    args = parser.parse_args()
    check(os.geteuid() == 0 and sys.flags.isolated and sys.dont_write_bytecode,
          "use sudo python3 -I -B")
    os.umask(0o077)
    os.environ.clear()
    os.environ.update(PATH="/usr/bin:/usr/sbin:/bin:/sbin", LC_ALL="C", TERM="dumb", HOME="/root")
    os.chdir("/")
    trust(HERE / "console")
    regular(Path(__file__).resolve())
    regular(HERE.parent / "tools/menu.py")
    trust(HERE.parent / "tools")
    check(re.fullmatch("[0-9a-f]{64}", args.receipt), "need original receipt hash")
    identity(args.boot)
    with locked():
        original, base, full, files = layout(args.receipt)
        current = status(base, full, files)
        print(f"ML1_SELECTION={current} ML1_STAGE_BOOT={original}")
        if args.status:
            return
        if args.withdraw:
            check(current != "clean", "nothing to withdraw")
            check(current != "armed" or args.boot == original, "unexpected unconsumed selection after reboot")
            withdraw(base, full, files)
            print("ML1_WITHDRAWN_LPAT31_UNCHANGED")
            return
        check(args.boot == original and current == "clean", "not a fresh staged boot")
        check(args.archive and args.archive.is_absolute() and not args.archive.is_symlink(),
              "need absolute ZIP path")
        regular(HERE / "stage.py")
        trust(HERE.parent / "arch")
        regular(HERE.parent / "arch/verify-lab.py")
        stage = runpy.run_path(str(HERE / "stage.py"))
        stage["trusted_tools"]()
        check(args.run in stage["RUNS"], "unknown Actions run")
        arm(args, stage, base, full, files)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as err:
        sys.exit(f"ML1 trial stopped: {err}; inspect --status before further action")
