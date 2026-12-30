#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive AUD1 from the checked MAP1 recipe, never from an installed kernel."""
import hashlib
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
TABLE = "sound/soc/intel/common/soc-acpi-intel-cht-match.c"
SCOPED = "90cff0d2d2a3c02d34cfc1390b22e9cb5eb4f64f5790ff23ed7f9a20e2e07692"


def sha(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def derive(dst):
    parent = HERE.parent / "display/recipe.py"
    patch = HERE / "scoped.patch"
    if sha(parent) != "4363cd60eef7cc3fd098fd093e614ad0dc6fd5c37ca5a335c00857537ae497b4":
        raise ValueError("Requalify the MAP1 generator")
    if sha(patch) != "6cf82be404b41cfcd4204768266ef1309066523370cea724c358f7d45af3043f":
        raise ValueError("Requalify the RT5659 selector")
    subprocess.run([sys.executable, "-IB", parent, dst], check=True)
    manifest = dst / "SHA256SUMS"
    if sha(manifest) != "e320b34e041c250c06debd10803711094ad457dbc6f5e1881deb80097892274a":
        raise ValueError("Unexpected MAP1 recipe")
    files = [line.split("  ", 1)[1] for line in manifest.read_text().splitlines()]
    for name in ("build.sh", "tools/package.sh", "tools/config.sh", "tools/modules.py",
                 "arch/verify-pair.py", "arch/test-pci.py", "mipad2_defconfig"):
        path = dst / name
        text = path.read_text()
        if text.count("-mipad2-map1") != 1:
            raise ValueError(name)
        path.write_text(text.replace("-mipad2-map1", "-mipad2-aud1").replace("MAP1", "AUD1"))

    audio = dst / "patches/05-audio.patch"
    prefix, sep, rest = audio.read_text().partition(f"diff --git a/{TABLE} b/{TABLE}\n")
    if not sep or "diff --git " in rest or not patch.read_text().startswith(sep):
        raise ValueError("Expected the CHT table last in 05-audio")
    audio.write_text(prefix + patch.read_text())
    board = dst / "patched.sha256"
    old = "874f887e8dce812a5d63edec1a2cefc0db90b45a01c98e92ae29340bbcdf7248  " + TABLE
    if board.read_text().splitlines().count(old) != 1:
        raise ValueError("Unexpected original table")
    board.write_text(board.read_text().replace(old, SCOPED + "  " + TABLE))
    manifest.write_text("".join(f"{sha(dst / name)}  {name}\n" for name in files))
    if sha(manifest) != "13d490a68974d4d68d890ecc6a1c3a1969efb84f3df8d0789a43cd24c6cd1ca7":
        raise ValueError("Unexpected AUD1 recipe")


if __name__ == "__main__":
    derive(Path(sys.argv[1]))
