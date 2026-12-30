#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare every imported symbol version in the 37 ML2 modules with this build."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

symvers, package = map(Path, sys.argv[1:])
rel = "7.4.0-mipad2-ml2"
versions = {}
for row in symvers.read_text().splitlines():
    crc, name, *_ = row.split()
    if name in versions:
        sys.exit(f"Duplicate export: {name}")
    versions[name] = int(crc, 16)
report = json.loads((package / "artifacts/modules.json").read_text())
paths = sorted(report["module_sha256"])
if len(paths) != 37 or report["kernelrelease"] != rel:
    sys.exit("Wrong release or module count")
total = 0
for name in paths:
    path = package / "lib/modules" / rel / name
    if hashlib.sha256(path.read_bytes()).hexdigest() != report["module_sha256"][name]:
        sys.exit(f"Wrong installed module: {name}")
    data = subprocess.check_output(["modprobe", "--show-modversions", path], text=True)
    refs = set()
    for row in data.splitlines():
        crc, symbol = row.split()
        if versions.get(symbol) != int(crc, 16):
            sys.exit(f"Version mismatch: {path.name}: {symbol}")
        refs.add(symbol)
        total += 1
    if "module_layout" not in refs:
        sys.exit(f"Missing module_layout: {path.name}")
print(f"PASS: {len(paths)} ML2 modules, {total} symbol versions match this Module.symvers")
