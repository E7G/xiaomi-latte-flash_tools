#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prepare one pinned Actions ZIP in a private VM test directory."""
import json
import os
from pathlib import Path
import runpy
import sys

if os.geteuid() == 0:
    sys.exit("Run as an ordinary Arch user")
stage = runpy.run_path(str(Path(__file__).resolve().parents[1] / "stage.py"))
verify = stage["VERIFY"]
source = Path(sys.argv[1])
digest = verify["digest"](source)
runs = [run for run, pin in stage["RUNS"].items() if pin == digest]
verify["require"](len(runs) == 1, "unrecognized ML1 ZIP")
root = Path("lab").absolute()
verify["unpack"](source, digest, root)
package, = root.glob("package.*")
art = package / "artifacts"
archive = verify["verify_evidence"](root, art)
verify["verify_modules"](art, archive, Path("stage").absolute())
modules = json.loads((art / "modules.json").read_text())["module_sha256"]
names = sorted(Path(name).name.removesuffix(".ko.zst").replace("-", "_") for name in modules)
verify["require"](len(names) == len(set(names)) == 37, "incomplete module list")
Path("ml1-modules").write_text("".join(name + "\n" for name in names))
print(f"ML1_VALIDATED_RUN={runs[0]} SHA256={digest}")
