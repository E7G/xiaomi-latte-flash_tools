#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Reject stale board or builder inputs before creating a MAP1 source directory."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as temp:
    staging = Path(temp) / "harness"
    out = Path(temp) / "recipe"
    subprocess.run([sys.executable, "-IB", here / "harness.py", staging], check=True)
    command = [sys.executable, "-IB", staging / "display/recipe.py", out]
    for name in ("display/chv-init.patch", "display/stock.sha256", "binder/recipe.py",
                 "binder/ml2.config", "patches/02-display.patch", "tools/package.sh", "build.sh"):
        path = staging / name
        data = path.read_bytes()
        path.write_bytes(data + b"\n")
        result = subprocess.run(command, capture_output=True)
        if result.returncode == 0 or out.exists():
            sys.exit(f"Unexpected acceptance or output: {name}")
        print(f"Rejected: {name}")
        path.write_bytes(data)
    subprocess.run(command, check=True)
    digest = hashlib.sha256((out / "SHA256SUMS").read_bytes()).hexdigest()
    if digest != "e320b34e041c250c06debd10803711094ad457dbc6f5e1881deb80097892274a":
        sys.exit("Unexpected MAP1 recipe digest")
    print("MAP1 recipe matched")
