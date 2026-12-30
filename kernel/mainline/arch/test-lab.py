#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Run offline verifier and reject mismatched evidence; never edit the original ZIP."""
from pathlib import Path
import runpy
import sys
import tempfile

lab = runpy.run_path(str(Path(__file__).with_name("verify-lab.py")))
source = Path(sys.argv[1])
digest = lab["digest"](source)
with tempfile.TemporaryDirectory(prefix="ml1-test-") as tmp:
    root = Path(tmp) / "lab"
    try:
        lab["unpack"](source, "0" * 64, root)
    except ValueError as exc:
        if str(exc) != "wrong ZIP SHA-256":
            raise
    else:
        sys.exit("accepted a mismatched digest")
    lab["unpack"](source, digest, root)
    art, = root.glob("package.*/artifacts")
    verify = lab["verify_evidence"]
    archive = verify(root, art)
    lab["verify_modules"](art, archive, Path(tmp) / "stage")
    rollback = root / "arch/rollback"
    for path, message in (
        (art / "module-cert.der", "inconsistent"),
        (root / "arch/slot/vmlinuz", "slot kernel mismatch"),
        (root / "arch/slot/initramfs-serial.img", "inconsistent"),
        (root / "arch/no-udc/tested.sha256", "inconsistent"),
        (root / "efi/tested.sha256", "inconsistent"),
        (rollback / "first.env", "bad first.env"),
        (rollback / "second.grubenv", "GRUB state mismatch"),
        (rollback / "second.clean.log", "boot failure"),
    ):
        before = path.read_bytes()
        path.write_bytes(before + b"\nKernel panic\n")
        try:
            verify(root, art)
        except ValueError as exc:
            if not str(exc).startswith(message):
                raise
        else:
            sys.exit(f"accepted a corrupted {path.name}")
        path.write_bytes(before)
print("PASS: rejected wrong archive digest and eight changed evidence files")
