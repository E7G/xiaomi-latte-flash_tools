#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prepare MAP1-only console tools offline. No access to the tablet or /boot."""
import argparse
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
INPUTS = "88e3a6a67d0be296a34b3acf3a154eed9cb717b8d1865ce2aba494f5548c3422"
RUN = "52688720569"
PIN = "910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9"
# grub-editenv create; set saved_entry=mipad2-7215-lpat31-once next_entry=mipad2-740-map1-once
ARMED = "931c9a80f0b4b440976d537bb78b57f03e20a30cd3a58d3e21c20016c487b3d5"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def checked_recipe(work):
    pins = HERE / "tablet.sha256"
    if sha(pins) != INPUTS:
        raise ValueError("Review changed tablet templates")
    for manifest in (pins, BASE / "binder/tablet.sha256"):
        subprocess.run(["sha256sum", "-c", "--strict", "--quiet", manifest], cwd=BASE, check=True)
    inputs = work / "inputs"
    runpy.run_path(str(HERE / "verify.py"))["render"](inputs)
    rec = work / "recipe"
    subprocess.run([sys.executable, "-IB", inputs / "display/arch-lab.py", rec], check=True)
    for name, expected in (
        ("SHA256SUMS", "e320b34e041c250c06debd10803711094ad457dbc6f5e1881deb80097892274a"),
        ("arch/SHA256SUMS", "4f750bdcb34b3ae02dcf32dcdbf62473dd446e68b0ae93367656722be0d34e36"),
        ("patched.sha256", "dbe3a3800435ff16c2737a1d33a7cc5d146568bec84b2a9377438f6d9fe725f7"),
    ):
        if sha(rec / name) != expected:
            raise ValueError(f"Unexpected MAP1 {name}")
    return rec, inputs / "display"


def console(root, tests, replace):
    # Only generate console templates here. Never reuse a different kernel's
    # recipe, module checks, release verifier or initramfs in the final kit.
    template = runpy.run_path(str(BASE / "binder/tablet-kit.py"))
    template["stage_tools"](root, replace)
    if tests:
        template["test_tools"](root, replace)
    for path in [root / "tools/preflight.sh", *sorted((root / "tablet").rglob("*"))]:
        if not path.is_file():
            continue
        text = path.read_text().replace("ml2", "map1").replace("ML2", "MAP1")
        for key, value in (("ARMED", ARMED), ("RUN", RUN), ("PIN", PIN)):
            text = text.replace(template[key], value)
        path.write_text(text)
        if "ml2" in path.name:
            path.rename(path.with_name(path.name.replace("ml2", "map1")))
    old = "mipad2-740-ml1-once"
    new = "mipad2-740-ml2-once"
    replace(root / "tools/preflight.sh", old, f"{old} {new}")
    if tests:
        p = root / "tablet/test-stage.sh"
        start = 'echo \'menuentry "other" --id ' + old
        text = p.read_text()
        case = text[text.index(start):text.index("oldboot=$boot")]
        replace(p, case, case + case.replace(old, new))
        replace(p, "RUN_ID=52643884653", "RUN_ID=" + template["RUN"])


def generate(output, tests):
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        rec, host = checked_recipe(work)
        replace = runpy.run_path(str(BASE / "binder/recipe.py"))["replace"]
        root = work / "kit"
        (root / "arch").mkdir(parents=True)
        console(root, tests, replace)
        files = ["SHA256SUMS", "patched.sha256", "tests/list", "tools/menu.py", "tools/config.sh",
                 "tools/modules.py", "arch/verify-pair.py", "arch/test-pci.py", "arch/pci-aliases.txt",
                 "arch/mipad2-initrd-usb-serial", "arch/mipad2-initrd-usb-serial.service"]
        if tests:
            files.append("arch/test-rollback.sh")
        for name in files:
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(rec / name, root / name)
        verifier = root / "arch/verify.py"
        shutil.copyfile(host / "check-versions.py", root / "arch/check-versions.py")
        shutil.copyfile(host / "verify.py", verifier)
        replace(verifier, "PIN = None", f'PIN = "{PIN}"')
        replace(verifier, '    rec = tmp / "recipe"\n    run(sys.executable, "-I", "-B", HERE / "arch-lab.py", rec)',
                "    rec = HERE.parent")
        paths = sorted(p for p in root.rglob("*") if p.is_file())
        for path in paths:
            if path.suffix == ".py":
                compile(path.read_bytes(), str(path), "exec")
            elif path.suffix == ".sh":
                subprocess.run(["bash", "-n", path], check=True)
        manifest = root / "KIT.sha256"
        manifest.write_text("".join(f"{sha(p)}  {p.relative_to(root)}\n" for p in paths))
        subprocess.run(["mv", "-T", "--no-clobber", "--", root, output], check=True)
        if root.exists():
            raise SystemExit("Destination already exists")
    print("MAP1_KIT_SHA256=" + sha(output / "KIT.sha256"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("output", type=Path)
    parser.add_argument("--with-tests", action="store_true", help="isolated tests only; never deploy")
    args = parser.parse_args()
    if os.geteuid() == 0 or os.path.lexists(args.output) or not args.output.parent.is_dir():
        parser.error("use an ordinary Linux user and a new directory")
    generate(args.output, args.with_tests)
