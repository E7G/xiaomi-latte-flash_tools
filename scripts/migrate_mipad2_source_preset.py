#!/usr/bin/env python3
"""One-time conversion of a stock R32/R33 preset, before a package upgrade."""

import argparse
import os
import re
import stat
import tempfile
from pathlib import Path


BASE = "linux-latte-integrated-7-2"
PRESET = Path(f"etc/mkinitcpio.d/{BASE}.preset")
RECEIPT = Path(f"usr/share/doc/{BASE}/kernel-release")
TEMPLATE = Path(__file__).resolve().parents[1] / "device_files/mipad2-source-7.2.preset"
RELEASE = rb"7\.2\.(?:0|[1-9][0-9]*)-mipad2-integrated-r[1-9][0-9]*"
START = b"# BEGIN MIPAD2 SOURCE KERNEL RELEASE\n"
END = b"# END MIPAD2 SOURCE KERNEL RELEASE\n"


def regular(root: Path, relative: Path):
    """Refuse symlinks in the specific files/parents the migration trusts."""
    path = root / relative
    if any((root / parent).is_symlink() for parent in relative.parents):
        raise ValueError(f"symlinked parent: {relative}")
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise ValueError(f"not a regular file: {relative}")
    return path, info


def revision(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid,
            info.st_nlink, info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def migrate(root: Path, *, check_only=False):
    preset, before = regular(root, PRESET)
    if before.st_nlink != 1:
        raise ValueError("refusing a multiply linked preset")
    receipt, _ = regular(root, RECEIPT)
    release = receipt.read_bytes().removesuffix(b"\n")
    if re.fullmatch(RELEASE, release) is None:
        raise ValueError("not an installed Mi Pad 2 7.2 source-build release")
    modules = Path("usr/lib/modules") / release.decode("ascii")
    _, image = regular(root, modules / "vmlinuz")
    pkgbase, _ = regular(root, modules / "pkgbase")
    if not image.st_size or pkgbase.read_bytes() != (BASE + "\n").encode():
        raise ValueError("installed kernel does not match the source receipt")

    original = preset.read_bytes()
    template = TEMPLATE.read_bytes()
    first = template.index(START)
    last = template.index(END, first) + len(END)
    block = template[first:last]
    if original == template or (
        original.startswith(b'ALL_config="/etc/mkinitcpio.conf"\n' + block)
        and original.count(START) == original.count(END) == 1
    ):
        return "already migrated"

    # Match the line in its stock position. Do not source the old preset,
    # migrate a different/custom image path, or touch per-preset options.
    current = b'ALL_kver="/usr/lib/modules/' + release + b'/vmlinuz"\n'
    header = b'ALL_config="/etc/mkinitcpio.conf"\n'
    if (not original.startswith(header + current) or
            len(re.findall(rb"(?m)^[ \t]*ALL_kver[ \t]*=", original)) != 1 or
            START in original or END in original):
        raise ValueError("not the stock kernel assignment for this installed release")
    if check_only:
        return "stock preset can be migrated before upgrade"
    updated = header + block + original[len(header + current):]
    with tempfile.NamedTemporaryFile(dir=preset.parent, delete=False) as file:
        temporary = Path(file.name)
        try:
            os.fchown(file.fileno(), before.st_uid, before.st_gid)
            os.fchmod(file.fileno(), stat.S_IMODE(before.st_mode))
            file.write(updated)
            file.flush()
            os.fsync(file.fileno())
            if revision(preset.lstat()) != revision(before) or preset.read_bytes() != original:
                raise ValueError("preset changed during migration")
            os.replace(temporary, preset)
        finally:
            temporary.unlink(missing_ok=True)
    return "migrated stock kernel assignment; other options unchanged"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="verify compatibility without writing anything")
    args = parser.parse_args()
    if not args.check and os.geteuid() != 0:
        parser.error("run as root to migrate the preset")
    try:
        print(migrate(Path("/"), check_only=args.check))
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Mi Pad 2 preset not changed: {exc}\n")


if __name__ == "__main__":
    main()
