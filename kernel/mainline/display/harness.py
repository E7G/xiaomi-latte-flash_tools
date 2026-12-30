#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Create isolated MAP1 build/VM tools from pinned templates, never an installer."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

BASE = Path(__file__).resolve().parent.parent


def render(root):
    if not os.geteuid():
        sys.exit("Run as a regular user")
    for directory, manifest in ((BASE, "SHA256SUMS"), (BASE / "arch", "SHA256SUMS"),
                                (BASE, "display/qualification.sha256")):
        subprocess.run(["sha256sum", "--quiet", "--strict", "-c", manifest], cwd=directory, check=True)
    root.mkdir(mode=0o755)
    files = {"SHA256SUMS", "arch/SHA256SUMS", "build.sh", "binder/recipe.py",
             "binder/ml2.config", "display/recipe.py", "display/stock.sha256",
             "display/chv-init.patch"}
    for subdir in (Path("."), Path("arch")):
        manifest = (BASE / subdir / "SHA256SUMS").read_text()
        for row in manifest.splitlines():
            name = subdir / row.split("  ", 1)[1]
            if name.is_absolute() or ".." in name.parts:
                raise ValueError(name)
            files.add(str(name))
    for name in files:
        (root / name).parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(BASE / name, root / name)
    for name in ("build.sh", "container.sh", "test-vm.sh", "ipc.c", "check-versions.py",
                 "qualify.sh", "arch-lab.py"):
        text = (BASE / "binder" / name).read_text()
        if name == "arch-lab.py":
            text = text.replace("binder/recipe.py", "display/recipe.py")
            text = text.replace('recipe["checksum"]', 'recipe["sha"]')
        if name == "build.sh":
            text = text.replace('WORK="$WORK/binder"', 'WORK="$WORK/map1"')
        if name == "container.sh":
            text = text.replace("/mainline/binder/", "/mainline/display/")
            text = text.replace("work/binder/", "work/map1/")
        if name == "test-vm.sh":
            text = text.replace("ML[12]_", "(ML1|MAP1)_")
        text = text.replace("ml2", "map1").replace("ML2", "MAP1")
        (root / "display" / name).write_text(text)
    # The Arch container runs as a different user. Include no host output or keys.
    for path in root.rglob("*"):
        path.chmod(0o755 if path.is_dir() else 0o644)
    root.chmod(0o755)


if __name__ == "__main__":
    render(Path(sys.argv[1]))
