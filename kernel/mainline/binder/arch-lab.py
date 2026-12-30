#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate a private ML2 Arch test harness from the pinned ML1 VM tools."""
from pathlib import Path
import runpy
import subprocess
import sys

base = Path(__file__).resolve().parent.parent
recipe = runpy.run_path(str(base / "binder/recipe.py"))
digest = recipe["checksum"]
src = base / "arch"
if digest(src / "SHA256SUMS") != "f60338319273c4e1cb536cb98792f463bd0ee0b19d82d26732ce1ebf36c06589":
    sys.exit("Unqualified Arch harness; review the changes before regenerating ML2")
subprocess.run(["sha256sum", "-c", "--quiet", "SHA256SUMS"], cwd=src, check=True)
root = Path(sys.argv[1])
recipe["derive"](root)
arch = root / "arch"
# Keep the kernel recipe hash intact. Add only a VM renderer and Arch test files.
for name in (
    "tools/menu.py", "arch/prepare.sh", "arch/arch.conf", "arch/mipad2-ml1-serial",
    "arch/mipad2-initrd-usb-serial", "arch/mipad2-initrd-usb-serial.service",
    "arch/test-boot.sh", "arch/test-rollback.sh", "arch/switch-root.c", "arch/fallback.c",
):
    data = (base / name).read_text()
    if name.endswith("test-rollback.sh"):
        # Only the three-argument test is qualified here; never invoke ML1 systemd tooling.
        data = data.replace('case "$#:${4:-}" in', '[[ $# == 3 ]] || exit 2\ncase "$#:${4:-}" in')
    (root / name.replace("ml1", "ml2")).write_text(data.replace("ml1", "ml2").replace("ML1", "ML2"))
paths = sorted(p for p in arch.iterdir() if p.is_file()) + [root / "tools/menu.py"]
(arch / "SHA256SUMS").write_text("".join(
    f"{digest(p)}  {p.name if p.parent == arch else '../tools/menu.py'}\n" for p in paths))
