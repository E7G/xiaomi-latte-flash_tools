#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive an isolated TG2 Arch serial image and VM harness. No installer."""
import os
from pathlib import Path
import runpy
import subprocess
import sys

HERE = Path(__file__).resolve().parent
BASE = HERE.parent


def render(root):
    if not os.geteuid():
        raise SystemExit("Run as a regular user")
    recipe = runpy.run_path(str(HERE / "recipe.py"))
    check = recipe["check"]
    check(BASE / "arch/SHA256SUMS", "f60338319273c4e1cb536cb98792f463bd0ee0b19d82d26732ce1ebf36c06589")
    check(BASE / "tools/menu.py", "87a823e631223e75994aa0137fb992b1fda5e90774ba6f039c8009e9f81b60b9")
    subprocess.run(["sha256sum", "--strict", "--quiet", "-c", "SHA256SUMS"],
                   cwd=BASE / "arch", check=True)
    recipe["derive"](root)
    # Do not edit the original recipe, install tools or allow the ML1-only systemd mode.
    for name in (
        "tools/menu.py", "arch/prepare.sh", "arch/arch.conf", "arch/mipad2-ml1-serial",
        "arch/mipad2-initrd-usb-serial", "arch/mipad2-initrd-usb-serial.service",
        "arch/test-boot.sh", "arch/test-rollback.sh", "arch/switch-root.c", "arch/fallback.c",
    ):
        data = (BASE / name).read_text()
        if name.endswith("test-rollback.sh"):
            case = 'case "$#:${4:-}" in'
            if data.count(case) != 1:
                raise ValueError("Review changed rollback modes")
            data = data.replace(case, '[[ $# == 3 ]] || exit 2\n' + case)
            # Avoid sgdisk's host-wide sync on WSL/FUSE. Write only the new
            # private image; retain the independent sgdisk and GRUB readback.
            commands = [line for line in data.splitlines() if line.startswith("sgdisk -o ")]
            if len(commands) != 1:
                raise ValueError("Review changed GPT fixture")
            data = data.replace(commands[0], r"""[[ -f vm.raw && ! -L vm.raw && $size == 224 ]]
printf 'label: gpt\nstart=2048,size=163840,type=U\nstart=165888,size=458752,type=L\n' |
    sfdisk --no-reread --no-tell-kernel vm.raw > "$out/gpt-create.txt"
sfdisk --verify vm.raw >> "$out/gpt-create.txt" """.rstrip())
        path = root / name.replace("ml1", "tg2")
        with path.open("x") as output:
            output.write(data.replace("ml1", "tg2").replace("ML1", "TG2"))
    arch = root / "arch"
    files = sorted(p for p in arch.iterdir() if p.is_file()) + [root / "tools/menu.py"]
    with (arch / "SHA256SUMS").open("x") as manifest:
        for path in files:
            print(recipe["sha"](path), path.name if path.parent == arch else "../tools/menu.py",
                  sep="  ", file=manifest)
    check(arch / "SHA256SUMS", "6928321c9512d4484615c5dac8c60d99d4df3e2bbb48034538e0507e6a2fe284")


if __name__ == "__main__":
    render(Path(sys.argv[1]))
