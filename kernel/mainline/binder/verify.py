#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline ML2 ZIP verification. No installation, device access or module loads."""

import argparse
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from hashlib import file_digest
from pathlib import Path

HERE = Path(__file__).resolve().parent
REL = "7.4.0-mipad2-ml2"
STABLE = "7.2.15-mipad2-integrated-lpat31"
FALLBACK = "b6dc61cae805acc46396af2bd718bd5cd95eafd48535aad9738ae4c0a3369bca"
KERNEL = "vmlinuz-" + REL
ARCHIVE = f"modules-{REL}.tar.zst"
CONFIG = "config-" + REL
# GitHub run 52667279543, artifact 18207531728, source 6ec4819c33cd6f9ad9bf86534a8d6a70cf1297ba.
PIN = "e7fd4e4c252bceb7881e2d2bd9923ad4683d871cf7600fbc9ca0ca6d8770df0d"


def need(ok, reason):
    if not ok:
        raise ValueError(reason)


def digest(path):
    with path.open("rb") as f:
        return file_digest(f, "sha256").hexdigest()


def manifest(path, hashes):
    need(
        sorted(path.read_text().splitlines()) == sorted(f"{h}  {name}" for name, h in hashes.items()),
        f"inconsistent {path.name}",
    )


def run(*args):
    return subprocess.check_output(args, text=True, timeout=120)


def unpack(source, expected, root):
    # Bind verification and extraction to a private, bounded copy of the upload.
    with source.open("rb") as f, tempfile.TemporaryFile() as copy:
        info = os.fstat(f.fileno())
        need(
            stat.S_ISREG(info.st_mode) and 0 < info.st_size <= 96 << 20,
            "invalid ZIP size",
        )
        remain = info.st_size
        while remain:
            chunk = f.read(min(1 << 20, remain))
            need(chunk, "truncated ZIP")
            copy.write(chunk)
            remain -= len(chunk)
        copy.seek(0)
        need(file_digest(copy, "sha256").hexdigest() == expected, "wrong ZIP digest")
        copy.seek(0)
        with zipfile.ZipFile(copy) as z:
            items = z.infolist()
            need(
                len(items) <= 128 and sum(i.file_size for i in items) <= 192 << 20,
                "oversize contents",
            )
            for item in items:
                name = item.filename
                need(
                    re.fullmatch(
                        r"(?:(?:vm|artifacts)/[A-Za-z0-9_./-]+|Module\.symvers|sdk-(?:pins|packages)\.txt|busybox\.sha256)",
                        name,
                    )
                    and not {"", ".", ".."}.intersection(name.split("/")),
                    "invalid ZIP path",
                )
                target = root / name
                target.parent.mkdir(parents=True, exist_ok=True)
                with z.open(item) as data, target.open("xb") as out:
                    shutil.copyfileobj(data, out)


def unpack_modules(archive, stage):
    with subprocess.Popen(["zstd", "-dc", archive], stdout=subprocess.PIPE) as proc:
        with tarfile.open(mode="r|", fileobj=proc.stdout) as tar:
            total = 0
            for item in tar:
                if item.isdir():
                    continue
                total += item.size
                need(
                    item.isfile()
                    and total < 64 << 20
                    and item.name.startswith(f"lib/modules/{REL}/")
                    and not {"..", ".", ""}.intersection(item.name.split("/")),
                    "invalid module tree",
                )
                target = stage / item.name
                target.parent.mkdir(parents=True, exist_ok=True)
                with target.open("xb") as out:
                    shutil.copyfileobj(tar.extractfile(item), out)
        while proc.stdout.read(1 << 20):
            pass
    need(proc.returncode == 0, "zstd failure")


def newc(data):
    """Read newc records without creating any archive path, symlink or device."""
    entries = {}
    pos = 0
    for _ in range(4096):
        need(
            re.fullmatch(rb"070701[0-9a-fA-F]{104}", data[pos : pos + 110]),
            "invalid newc header",
        )
        fields = [int(data[pos + i : pos + i + 8], 16) for i in range(6, 110, 8)]
        mode, size, namesize = fields[1], fields[6], fields[11]
        start = pos + 110
        end = start + namesize
        payload = (end + 3) & ~3
        pos = (payload + size + 3) & ~3
        need(
            0 < namesize <= 4096 and pos <= len(data) and data[end - 1] == 0,
            "invalid newc lengths",
        )
        name = data[start : end - 1].decode()
        if stat.S_ISDIR(mode):
            name = name.removesuffix("/")
        if name == "TRAILER!!!":
            need(size == 0, "invalid trailer")
            return entries, data[pos:].lstrip(b"\0")
        need(
            not {"..", ".", ""}.intersection(name.split("/"))
            and "\0" not in name
            and name not in entries,
            "invalid newc path",
        )
        entries[name] = (mode, data[payload : payload + size])
    raise ValueError("no newc trailer")


def check_initrd(image, arch, stage, tmp):
    """Check real boot bytes, not just contents.txt. ML2 uses early newc + zstd newc."""
    early, packed = newc(image.read_bytes())
    need(packed.startswith(b"\x28\xb5\x2f\xfd"), "missing zstd initramfs")
    compressed = tmp / "main.zst"
    compressed.write_bytes(packed)
    with subprocess.Popen(["zstd", "-dc", compressed], stdout=subprocess.PIPE) as proc:
        raw = proc.stdout.read((128 << 20) + 1)
        if len(raw) > 128 << 20:
            proc.kill()
            raise ValueError("oversized initramfs")
    need(proc.returncode == 0, "bad initramfs zstd")
    main, tail = newc(raw)
    need(not tail, "unexpected initramfs tail")
    for name in early.keys() & main.keys():
        need(
            (stat.S_ISDIR(early[name][0]) and stat.S_ISDIR(main[name][0]))
            or (stat.S_ISLNK(early[name][0]) and early[name] == main[name]),
            f"overlapping initramfs path {name}",
        )
    files = early | main
    unit = "usr/lib/systemd/system/"
    helper = "mipad2-initrd-usb-serial"
    service = helper + ".service"
    for name, expected in [
        ("init", b"usr/lib/systemd/systemd"),
        (unit + "initrd.target.wants/" + service, ("/" + unit + service).encode()),
        (
            unit + "sysinit.target.wants/sys-kernel-config.mount",
            ("/" + unit + "sys-kernel-config.mount").encode(),
        ),
    ]:
        mode, data = files[name]
        need(stat.S_ISLNK(mode) and data == expected, f"bad boot link {name}")
    for name in ["usr/local/libexec/" + helper, unit + service]:
        mode, data = files[name]
        need(
            stat.S_ISREG(mode)
            and (name.endswith(".service") or mode & 0o100)
            and data == (arch / Path(name).name).read_bytes(),
            f"wrong serial file {name}",
        )
    modules = {f"usr/lib/modules/{REL}/kernel/fs/{m}.ko.zst" for m in ("autofs/autofs4", "erofs/erofs")}
    need(
        {name for name in files if re.search(r"\.ko(?:\.[^/]+)?$", name)} == modules,
        "unexpected initramfs module set",
    )
    for name in modules:
        mode, data = files[name]
        need(
            stat.S_ISREG(mode) and data == (stage / name.removeprefix("usr/")).read_bytes(),
            f"embedded module mismatch {name}",
        )
    print("PASS: initramfs serial service, boot links and both embedded signed modules")


def check_logs(vm):
    rb = vm / "rollback"
    ip = vm / "ipc"
    saved = "saved_entry=mipad2-7215-lpat31-once\nnext_entry="
    for case, val in [
        ("initial", "mipad2-740-ml2-once"),
        ("first", ""),
        ("second", ""),
    ]:
        need((rb / (case + ".env")).read_text() == saved + val + "\n", "env " + case)
    for name in ("first", "second"):
        need(
            digest(rb / f"{name}.grubenv")
            == "cd98b4db18991cc4765b2cb32c9490f02892e53091edc857a4fe2600223f299c",
            "wrong consumed grubenv",
        )
    lines = (
        ["LATTE_IPC_GUEST=" + REL]
        + ["LATTE_IPC_MODULE=" + m for m in ("veth", "brcmutil", "cfg80211", "brcmfmac")]
        + [f"ML2_BINDER_V8 {name} anbox-{name}" for name in ("binder", "hwbinder", "vndbinder")]
        + ["ML2_BINDER_IPC_ROUNDTRIP_OK", "LATTE_IPC_END=" + REL]
    )
    need((ip / "result.txt").read_text().splitlines() == lines, "ipc marks")
    cases = [
        (ip / "guest.txt", lines),
        (vm / "no-udc/console", ["ML2_SWITCH_ROOT_PASS"]),
        (rb / "first.clean.log", ["QUAL_ONE_SHOT_CONSUMED=1", "ML2_SWITCH_ROOT_PASS"]),
        (rb / "second.clean.log", ["QUAL_LPAT31_PASS=1"]),
    ]
    for path, marks in cases:
        log = path.read_text(errors="replace").splitlines()
        need(
            not any(
                re.search(
                    r"BUG:|Oops:|Kernel panic|LATTE_IPC_FAIL|ML2_SWITCH_ROOT_FAIL|QUAL_(FAILURE|GRUBENV_WRITE_FAILED)=",
                    s,
                )
                for s in log
            ),
            path.name,
        )
        need(
            [s for s in log if s.startswith(("LATTE_IPC_", "ML2_BINDER_", "ML2_SWITCH_ROOT_", "QUAL_"))]
            == marks,
            "log " + path.name,
        )
    need(
        "ML2: early ACM unavailable" in (vm / "no-udc/console").read_text(errors="replace"),
        "missing no-UDC evidence",
    )
    # Cross-check the summaries against the original QEMU captures. Mirror
    # test-rollback.sh's CSI removal; do not otherwise strip or trim text.
    for source, cleaned in [
        (ip / "qemu.log", ip / "guest.txt"),
        (vm / "no-udc/log", vm / "no-udc/console"),
        (rb / "first.serial.log", rb / "first.clean.log"),
        (rb / "second.serial.log", rb / "second.clean.log"),
    ]:
        data = source.read_bytes()
        if source.parent == rb:
            data = re.sub(rb"\x1b\[[0-?]*[ -/]*[@-~]", b"", data)
        need(data.replace(b"\r", b"") == cleaned.read_bytes(), "raw log " + source.name)
    print("PASS: IPC v8, no-UDC, Btrfs one-shot and LPAT31 rollback records")


def verify(root, tmp):
    art = root / "artifacts"
    vm = root / "vm"
    ip = vm / "ipc"
    rb = vm / "rollback"
    slot = vm / "slot"
    rec = tmp / "recipe"
    run(sys.executable, "-I", "-B", HERE / "arch-lab.py", rec)
    names = [
        KERNEL,
        ARCHIVE,
        CONFIG,
        "System.map-" + REL,
        "modules.json",
        "module-cert.der",
        "config-audit.log",
        "host.log",
        "recipe.sha256",
        "patched.sha256",
    ]
    hashes = {k: digest(art / k) for k in names}
    manifest(art / "SHA256SUMS", hashes)
    need(
        digest(rec / "SHA256SUMS") == hashes["recipe.sha256"]
        and digest(rec / "patched.sha256") == hashes["patched.sha256"],
        "wrong recipe",
    )
    audit = run("sh", rec / "tools/config.sh", art / CONFIG, "mainline-7.4")
    need(
        audit == (art / "config-audit.log").read_text() == (ip / "audit.log").read_text(),
        "config audit",
    )
    cases = (rec / "tests/list").read_text().splitlines()
    need(
        [s[6:] for s in (art / "host.log").read_text().splitlines() if s.startswith("Test: ")] == cases,
        "host suite",
    )
    run(sys.executable, "-I", "-B", rec / "arch/verify-pair.py", art)
    print(
        f"PASS: embedded ML2 config and certificate, {len(audit.splitlines())} settings, {len(cases)} host suite records"
    )
    stage = tmp / "pkg"
    stage.mkdir()
    (stage / "artifacts").symlink_to(art)
    unpack_modules(art / ARCHIVE, stage)
    modules = stage / "lib/modules" / REL
    mods = run(
        sys.executable,
        "-I",
        "-B",
        rec / "tools/modules.py",
        modules,
        art / "module-cert.der",
        REL,
    )
    need(
        mods == (art / "modules.json").read_text() == (ip / "modules.json").read_text(),
        "modules.json",
    )
    print("PASS: 37 signed modules + tamper control")
    symbols = run(
        sys.executable,
        "-I",
        "-B",
        HERE / "check-versions.py",
        root / "Module.symvers",
        stage,
    )
    need(symbols == (vm / "versions.txt").read_text(), "version log")
    print(symbols.strip())
    run("depmod", "-b", stage, REL)
    print(run(sys.executable, "-I", "-B", rec / "arch/test-pci.py", stage).strip())
    for test, subset in [
        (slot / "inputs.sha256", [KERNEL, ARCHIVE, "module-cert.der"]),
        (ip / "pair.sha256", [CONFIG, ARCHIVE, "module-cert.der"]),
    ]:
        manifest(test, {name: hashes[name] for name in subset})
    images = {name: digest(slot / name) for name in ("vmlinuz", "initramfs-serial.img")}
    need(images["vmlinuz"] == hashes[KERNEL], "kernel mismatch")
    manifest(
        slot / "SHA256SUMS",
        {
            **images,
            **{n: digest(slot / n) for n in ("inputs.sha256", "mkinitcpio.log", "contents.txt")},
        },
    )
    for case in (vm / "no-udc", rb):
        manifest(case / "tested.sha256", images)
    iphash = (ip / "tested.sha256").read_text().splitlines()
    need(len(iphash) == 3 and iphash[0] == hashes[KERNEL] + "  vmlinuz", "ipc kernel")
    need(
        re.fullmatch(r"[a-f0-9]{64}  root/ipc", iphash[1])
        and re.fullmatch(r"[a-f0-9]{64}  ramdisk\.gz", iphash[2]),
        "ipc test inputs",
    )
    prefix = "fit/@/var/lib/mipad2-kernel/"
    manifest(
        rb / "images.sha256",
        {
            prefix + REL + "/vmlinuz": hashes[KERNEL],
            prefix + STABLE + "/vmlinuz": FALLBACK,
        },
    )
    check_initrd(slot / "initramfs-serial.img", rec / "arch", stage, tmp)
    check_logs(vm)
    print("ML2_KERNEL_SHA256=" + hashes[KERNEL])
    print("ML2_INITRD_SHA256=" + images["initramfs-serial.img"])
    return stage


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument(
        "--sha256",
        default=PIN,
        help="Trusted Actions artifact digest (not calculated from an unknown download)",
    )
    args = parser.parse_args()
    need(os.geteuid() != 0, "use an ordinary Linux user")
    need(
        args.sha256 and re.fullmatch(r"(sha256:)?[0-9a-f]{64}", args.sha256),
        "need trusted Actions SHA256",
    )
    with tempfile.TemporaryDirectory(prefix="ml2-verify-") as folder:
        tmp = Path(folder)
        unpack(args.zip, args.sha256.removeprefix("sha256:"), tmp / "lab")
        verify(tmp / "lab", tmp)
    print("ML2_OFFLINE_PASS (not installed; no physical boot)")


if __name__ == "__main__":
    try:
        main()
    except (
        KeyError,
        ValueError,
        OSError,
        subprocess.SubprocessError,
        tarfile.TarError,
        zipfile.BadZipFile,
    ) as err:
        sys.exit(f"ML2 validation failed: {err}")
