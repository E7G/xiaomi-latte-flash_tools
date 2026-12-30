#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive a separate TG2 lab. Keep the published recipes and binaries immutable."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
AUDIO = HERE.parent / "audio"
BOARD = "drivers/platform/x86/x86-android-tablets/"
AFTER = {
    "core.c": "3197eb0a707e5d06181b60ec4fb70316879c1926fb7cbb7baf45b83424e17026",
    "other.c": "b935a14de748c256d2eaf9eaa4fa5d6a9d990197160a3fcb30aa3cfdb597d817",
    "x86-android-tablets.h": "49a05b3e6639375439923df99001281534d1faca7a6929ade41dc12cb4b7c7f7",
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check(path, expected):
    if sha(path) != expected:
        raise ValueError(f"Unexpected input: {path}")


def derive(dst):
    parent = AUDIO / "recipe.py"
    patch = HERE / "08-shared-touch.patch"
    test = HERE / "test.patch"
    check(parent, "323a0db4441f0be169c22b2322879c4d3283d32baf8d1259180ab8123d961822")
    check(patch, "481dd95131b5884311e4ba20e6fece14c610059047b40cb646a7b9e0ab394616")
    check(test, "4f32522bc8c819159482372763ff3d3b25b139b4e0e8891184964ce464f4c672")
    subprocess.run([sys.executable, "-IB", parent, dst], check=True)
    manifest = dst / "SHA256SUMS"
    check(manifest, "13d490a68974d4d68d890ecc6a1c3a1969efb84f3df8d0789a43cd24c6cd1ca7")
    files = [line.split("  ", 1)[1] for line in manifest.read_text().splitlines()]
    for name in ("build.sh", "tools/package.sh", "tools/config.sh", "tools/modules.py",
                 "arch/verify-pair.py", "arch/test-pci.py", "mipad2_defconfig"):
        path = dst / name
        text = path.read_text()
        if text.count("-mipad2-aud1") != 1:
            raise ValueError(name)
        path.write_text(text.replace("-mipad2-aud1", "-mipad2-tg2").replace("AUD1", "TG2"))

    # This patch depends on 01-tablet. A single dry run against vanilla
    # cannot check both layers, so apply it separately in the fresh tree.
    shutil.copyfile(patch, dst / patch.name)
    files.append(patch.name)
    build = dst / "build.sh"
    marker = 'git apply --whitespace=nowarn "$here"/patches/*.patch)'
    if build.read_text().count(marker) != 1:
        raise ValueError("Unexpected AUD1 patch order")
    build.write_text(build.read_text().replace(marker, marker[:-1] +
                     '\n        git apply "$here/08-shared-touch.patch")'))
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    subprocess.run(["git", "apply", "--no-index", test], cwd=dst, env=env, check=True)
    check(dst / "tests/mipad2-i2c-fallback-host-test.py",
          "d2e701cff6c45946e0888075775d90f8fbeb015980269c593713f0390c9d9dbf")
    board = dst / "patched.sha256"
    entries = {name: digest for digest, name in
               (line.split("  ", 1) for line in board.read_text().splitlines())}
    entries.update({BOARD + name: digest for name, digest in AFTER.items()})
    board.write_text("".join(f"{entries[name]}  {name}\n" for name in sorted(entries)))
    manifest.write_text("".join(f"{sha(dst / name)}  {name}\n" for name in sorted(files)))
    check(manifest, "707259fbe41d87a15f4da2b84e42c1d09365508d2a963775bb78472c518386e6")


if __name__ == "__main__":
    derive(Path(sys.argv[1]))
