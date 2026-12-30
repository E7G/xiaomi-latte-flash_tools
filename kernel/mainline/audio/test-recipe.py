#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Validate AUD1 with fresh inputs and changed-file controls outside the checkout."""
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
    dst = Path(temp) / "aud1"
    cmd = [sys.executable, "-IB", tree / "audio/recipe.py", dst]
    for name in ("audio/scoped.patch", "display/recipe.py", "display/chv-init.patch",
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
            "f6f8decee62ddf2cc89f2df1aea773f6991c2761acd1a6ec94c6dfedffc3e5c0"):
        sys.exit("Unexpected AUD1 files")
    if subprocess.run(cmd, capture_output=True).returncode == 0:
        sys.exit("Unexpected overwrite")
    print("AUD1: exact recipe, seven changed inputs and overwrite rejected")
