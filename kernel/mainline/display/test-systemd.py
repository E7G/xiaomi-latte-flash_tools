#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Boot the MAP1 release with a disposable Arch root and test console return in QEMU."""
import hashlib
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
BASE = HERE.parent
SOURCE = BASE / "binder"
PINS = {
    "test-systemd.py": "0b5b362598579ed206664a35ea6342990225203c9480b881d39c10a4cf2f8017",
    "systemd.sha256": "51f726e9b787664a21ddbbd0e86c22ff90596ced624454502e908477a9395820",
}


def main():
    if not os.geteuid() or len(sys.argv) != 4:
        sys.exit("Usage as ordinary user: test-systemd.py MAP1_ZIP LPAT31_TAR_ZST NEW_RESULTS")
    for name, expected in PINS.items():
        if hashlib.sha256((SOURCE / name).read_bytes()).hexdigest() != expected:
            sys.exit(f"Changed VM template: {name}")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        kit = runpy.run_path(str(HERE / "tablet-kit.py"))
        _, host = kit["checked_recipe"](root)
        replace = runpy.run_path(str(SOURCE / "recipe.py"))["replace"]
        shutil.copyfile(SOURCE / "systemd.sha256", host / "systemd.sha256")
        for line in (host / "systemd.sha256").read_text().splitlines():
            name = line.split("  ", 1)[1]
            dst = host.parent / name
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(BASE / name, dst)
        replace(host / "verify.py", "PIN = None", f'PIN = "{kit["PIN"]}"')
        script = host / "test-systemd.py"
        text = (SOURCE / script.name).read_text().replace("ml2", "map1").replace("ML2", "MAP1")
        script.write_text(text.replace("map1-binder-lab.zip", "map1-display-lab.zip"))
        replace(script, 'HERE / "recipe.py"', 'HERE.parent / "binder/recipe.py"')
        # sgdisk writes issue a global sync on WSL. Use sfdisk on the private
        # regular file without notifying the host; keep independent GRUB/GPT checks.
        replace(script, "    return script", '''    gpt = next(s for s in script.read_text().splitlines() if s.startswith("sgdisk -o "))
    replace(script, gpt, r"""[[ -f vm.raw && ! -L vm.raw && $size == 768 ]]
printf 'label: gpt\\nstart=2048,size=163840,type=U\\nstart=165888,size=1572864,type=L\\n' |
    sfdisk --no-reread --no-tell-kernel vm.raw > "$out/gpt-create.txt"
sfdisk --verify vm.raw >> "$out/gpt-create.txt" """)
    return script''')
        subprocess.run([sys.executable, "-IB", script, *sys.argv[1:]], check=True)


if __name__ == "__main__":
    main()
