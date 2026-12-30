#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Resolve observed Mi Pad 2 PCI IDs without loading modules or reading host aliases."""
import os
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
REL = "7.4.0-mipad2-ml1"


def verify_pci(stage):
    os.environ.pop("MODPROBE_OPTIONS", None)
    rows = [line.split() for line in (HERE / "pci-aliases.txt").read_text().splitlines()
            if line and not line.startswith("#")]
    if (not all(len(row) == 3 for row in rows) or len(rows) != 11
            or len({row[2] for row in rows}) != 11):
        sys.exit("Invalid PCI fixture")
    for slot, driver, alias in rows:
        # Resolve only, using the temporary module tree, not host aliases or uname.
        matches = subprocess.check_output(["modprobe", "-C", "/dev/null", "-d", stage, "-S", REL,
                                           "-R", alias], text=True).splitlines()
        if driver not in matches:
            sys.exit(f"{slot}: missing {driver}")
    print("PASS: 11 historical PCI driver aliases (not device binding)")


if __name__ == "__main__":
    verify_pci(Path(sys.argv[1]).resolve(strict=True))
