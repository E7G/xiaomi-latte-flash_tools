#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Validate TG2 with fresh inputs and changed-file controls outside the checkout."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

base = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as temp:
    tree = Path(temp) / "mainline"
    shutil.copytree(base, tree, ignore=shutil.ignore_patterns(".git", "__pycache__"))
    dst = Path(temp) / "tg2"
    cmd = [sys.executable, "-IB", tree / "touchguard/recipe.py", dst]
    for name in ("touchguard/08-shared-touch.patch", "touchguard/test.patch", "audio/recipe.py",
                 "audio/scoped.patch", "display/recipe.py", "display/chv-init.patch",
                 "binder/ml2.config", "patches/05-audio.patch", "patched.sha256", "tools/modules.py"):
        path = tree / name
        source = path.read_bytes()
        path.write_bytes(source + b"\n")
        result = subprocess.run(cmd, capture_output=True)
        if not result.returncode or dst.exists():
            sys.exit(f"Failed to reject changed {name}")
        path.write_bytes(source)
    subprocess.run(cmd, check=True)
    subprocess.run(["sha256sum", "--quiet", "-c", "SHA256SUMS"], cwd=dst, check=True)
    if hashlib.sha256((dst / "patched.sha256").read_bytes()).hexdigest() != (
            "566bacc986221e9d01a345ba9a975834b74c12d62e95f763d55cd0284e59ce9e"):
        sys.exit("Unexpected TG2 files")
    if subprocess.run(cmd, capture_output=True).returncode == 0:
        sys.exit("Unexpected overwrite")
    print("TG2: exact recipe, ten changed inputs and overwrite rejected")
