#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline validation of a trusted ML1 Actions ZIP. No module loads or installation."""
import argparse
from hashlib import file_digest
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
REL = "7.4.0-mipad2-ml1"
STABLE = "7.2.15-mipad2-integrated-lpat31"
FALLBACK = "b6dc61cae805acc46396af2bd718bd5cd95eafd48535aad9738ae4c0a3369bca"
# Only the qualified Actions archive from run 52641390153 / artifact 18195223705.
PIN = "6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def digest(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def unpack(source, expected, root):
    with source.open("rb") as stream:
        require(os.fstat(stream.fileno()).st_size <= 128 << 20, "oversized lab ZIP")
        require(file_digest(stream, "sha256").hexdigest() == expected, "wrong ZIP SHA-256")
        stream.seek(0)
        with zipfile.ZipFile(stream) as z:
            require(len(z.infolist()) <= 128 and sum(f.file_size for f in z.infolist()) <= 192 << 20,
                    "unexpected lab size")
            for item in z.infolist():
                name = item.filename
                require(re.fullmatch(r"(arch|efi|package\.[A-Za-z0-9]+)/[A-Za-z0-9_./-]+", name)
                        and not {"", ".", ".."}.intersection(name.split("/")), "invalid ZIP path")
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                with path.open("xb") as out:
                    out.write(z.read(item))


def manifest(path, expected):
    actual = path.read_text().splitlines()
    require(sorted(actual) == sorted(f"{value}  {key}" for key, value in expected.items()),
            f"inconsistent {path.relative_to(path.parents[2])}")


def verify_evidence(root, art):
    slot = root / "arch/slot"
    kernel = f"vmlinuz-{REL}"
    modules = f"modules-{REL}.tar.zst"
    names = [kernel, modules, "module-cert.der", "modules.json", f"config-{REL}",
             f"System.map-{REL}", "config-audit.log", "host.log", "patched.sha256", "recipe.sha256"]
    hashes = {name: digest(art / name) for name in names}
    manifest(art / "SHA256SUMS", hashes)
    for src, dst in (("SHA256SUMS", "recipe.sha256"), ("patched.sha256", "patched.sha256")):
        require(digest(HERE.parent / src) == hashes[dst], f"wrong kernel recipe: {dst}")
    manifest(root / "efi/tested.sha256", {name: hashes[name] for name in (kernel, modules)})
    manifest(slot / "inputs.sha256", {name: hashes[name] for name in (kernel, modules, "module-cert.der")})
    images = {"vmlinuz": hashes[kernel], "initramfs-serial.img": digest(slot / "initramfs-serial.img")}
    require(digest(slot / "vmlinuz") == hashes[kernel], "slot kernel mismatch")
    logs = {name: digest(slot / name) for name in ("contents.txt", "inputs.sha256", "mkinitcpio.log")}
    manifest(slot / "SHA256SUMS", {**images, **logs})
    no_usb = root / "arch/no-udc"
    rollback = root / "arch/rollback"
    for case in (no_usb, rollback):
        manifest(case / "tested.sha256", images)
    prefix = "fit/@/var/lib/mipad2-kernel/"
    manifest(rollback / "images.sha256", {prefix + STABLE + "/vmlinuz": FALLBACK,
                                         prefix + REL + "/vmlinuz": hashes[kernel]})
    marks = {
        root / "efi/guest.txt": [f"LATTE_EFI_BTRFS_OK {REL}"] + [
            "LATTE_MODULE_OK " + name for name in ("veth", "brcmutil", "cfg80211", "brcmfmac")],
        no_usb / "console": ["ML1_SWITCH_ROOT_PASS"],
        rollback / "first.clean.log": ["QUAL_ONE_SHOT_CONSUMED=1", "ML1_SWITCH_ROOT_PASS"],
        rollback / "second.clean.log": ["QUAL_LPAT31_PASS=1"],
    }
    for path, expected in marks.items():
        lines = path.read_text(errors="replace").splitlines()
        require(all(lines.count(item) == 1 for item in expected), f"missing or repeated marker: {path.name}")
        require(not any(re.search(r"Kernel panic|BUG:|Oops:|ML1_SWITCH_ROOT_FAIL|QUAL_(GRUBENV_WRITE_FAILED|FAILURE)=", line)
                        for line in lines), f"boot failure: {path.name}")
    require("ML1: early ACM unavailable" in (no_usb / "console").read_text(errors="replace"),
            "missing no-UDC test")
    second = (rollback / "second.clean.log").read_text(errors="replace")
    require("ML1_SWITCH_ROOT_PASS" not in second and "QUAL_ONE_SHOT_CONSUMED" not in second,
            "ML1 booted twice")
    saved = "saved_entry=mipad2-7215-lpat31-once\nnext_entry="
    for stage, value in (("initial", "mipad2-740-ml1-once"), ("first", ""), ("second", "")):
        require((rollback / f"{stage}.env").read_text() == saved + value + "\n", f"bad {stage}.env")
    env = (rollback / "first.grubenv").read_bytes()
    require(len(env) == 1024 and env == (rollback / "second.grubenv").read_bytes()
            and [line for line in env.splitlines() if not line.startswith(b"#")]
            == saved.encode().splitlines(), "GRUB state mismatch")
    print("PASS: kernel, serial image, EFI, no-UDC and ML1 -> LPAT31 VM records", flush=True)
    return art / modules


def verify_modules(art, archive, stage):
    python = [sys.executable, "-B"]
    subprocess.run([*python, HERE / "verify-pair.py", art], check=True)
    prefix = f"lib/modules/{REL}/"
    size = 0
    with subprocess.Popen(["zstd", "-dc", archive], stdout=subprocess.PIPE) as proc:
        with tarfile.open(mode="r|", fileobj=proc.stdout) as tar:
            for member in tar:
                if member.isdir():
                    continue
                size += member.size
                require(member.isfile() and member.name.startswith(prefix) and size < 64 << 20
                        and ".." not in member.name.split("/"), "invalid module tree")
                target = stage / member.name
                target.parent.mkdir(parents=True, exist_ok=True)
                with target.open("xb") as out:
                    out.write(tar.extractfile(member).read())
        while proc.stdout.read(65536):
            pass
    require(proc.returncode == 0, "zstd failed")
    report = subprocess.check_output([*python, HERE.parent / "tools/modules.py", stage / prefix,
                                      art / "module-cert.der", REL])
    require(report == (art / "modules.json").read_bytes(), "module verification report mismatch")
    print("PASS: 37 signed modules and tamper rejection", flush=True)
    subprocess.run(["depmod", "-b", stage, REL], check=True)
    subprocess.run([*python, HERE / "test-pci.py", stage], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument("--sha256", default=PIN, help="trusted Actions artifact SHA256 (default: 52641390153)")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="ml1-lab-") as folder:
        root = Path(folder) / "lab"
        unpack(args.zip, args.sha256.removeprefix("sha256:"), root)
        packages = list(root.glob("package.*"))
        require(len(packages) == 1, "need exactly one package")
        art = packages[0] / "artifacts"
        archive = verify_evidence(root, art)
        verify_modules(art, archive, Path(folder) / "stage")
    print("ML1_OFFLINE_PASS (not installed; no physical boot)")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError, tarfile.TarError, zipfile.BadZipFile) as err:
        sys.exit(f"ML1 validation failed: {err}")
