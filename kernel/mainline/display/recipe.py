#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive a separate MAP1 build recipe; do not mutate or rebrand ML1 or ML2 artifacts."""
import hashlib
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
BINDER = HERE.parent / "binder"
PINS = {
    BINDER / "recipe.py": "58673142e96da938525c49775ea883fd5cb4d40a89b0c5093a994e6de33b2e07",
    BINDER / "ml2.config": "f9ae12da5381df3e0792983a029c13bdcf6d5d3b288b2c79b5bdc5945696c023",
    HERE / "stock.sha256": "eb681a50951b43719943516cc0c3579be6805f0ab1edb535802b93a0262c6c26",
    HERE / "chv-init.patch": "29ae718e1e769624557eeee4a31e340cbaa343489821851a6e40384b74eb06d3",
}


def sha(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def derive(dst):
    for path, digest in PINS.items():
        if sha(path) != digest:
            raise ValueError(f"Unexpected recipe input: {path}")
    subprocess.run([sys.executable, "-I", "-B", BINDER / "recipe.py", dst], check=True)
    manifest = dst / "SHA256SUMS"
    if sha(manifest) != "93e4f453ecbed99b2bfcb905b410da8183fc77153da23f9256ec8fbd22b0c493":
        raise ValueError("Unexpected ML2 recipe")
    files = [line.split("  ", 1)[1] for line in manifest.read_text().splitlines()]
    for name in ("build.sh", "tools/package.sh", "tools/config.sh", "tools/modules.py",
                 "arch/verify-pair.py", "arch/test-pci.py", "mipad2_defconfig"):
        path = dst / name
        text = path.read_text()
        if text.count("-mipad2-ml2") != 1:
            raise ValueError(name)
        path.write_text(text.replace("-mipad2-ml2", "-mipad2-map1").replace("ML2", "MAP1"))

    patch = dst / "patches/02-display.patch"
    stock = (HERE / "stock.sha256").read_text()
    names = [row.split("  ", 1)[1] for row in stock.splitlines()]
    chunks = patch.read_text().split("diff --git ")[1:]
    if len(chunks) != 10 or [c.split()[0][2:] for c in chunks[:6]] != names:
        raise ValueError("Unexpected display patch order")
    patch.write_text((HERE / "chv-init.patch").read_text() +
                     "".join("diff --git " + c for c in chunks[6:]))
    board = dst / "patched.sha256"
    kept = [line for line in board.read_text().splitlines() if line.split("  ", 1)[1] not in names]
    board.write_text("\n".join(kept) + "\n" + stock +
                     "01c1311d635966dab3791fddbcee882a447b5309d6968980d7648796194981f3  "
                     "drivers/gpu/drm/i915/display/intel_display_power_map.c\n")
    if sha(board) != "dbe3a3800435ff16c2737a1d33a7cc5d146568bec84b2a9377438f6d9fe725f7":
        raise ValueError("Unexpected MAP1 board source hashes")
    with (dst / "objects.list").open("a") as out:
        out.write("drivers/gpu/drm/i915/display/intel_display_power_map.o\n")
    manifest.write_text("".join(f"{sha(dst / name)}  {name}\n" for name in files))


if __name__ == "__main__":
    derive(Path(sys.argv[1]))
