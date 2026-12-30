#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Reuse the reviewed ML2 offline checks with MAP1 identities, never an ML2 release pin."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
TEMPLATES = {
    "verify.py": "32507552119e5429e09ba13175accfc98e5095b1c793f5751b13dcce67749fce",
    "test-verify.py": "df11e93c7020be0dddfc55f7f6ab4711f3c6038d34979ea5a9729d552b5655b8",
}


def render(dst):
    subprocess.run([sys.executable, "-IB", HERE / "harness.py", dst], check=True)
    for name, expected in TEMPLATES.items():
        data = (HERE.parent / "binder" / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError(f"Review changed verifier: {name}")
        text = data.decode()
        if name == "verify.py":
            start = text.index("# GitHub run ")
            end = text.index("\n\ndef need(", start)
            text = text[:start] + "PIN = None\n" + text[end:]
        text = text.replace("ml2", "map1").replace("ML2", "MAP1")
        (dst / "display" / name).write_text(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument("--sha256", required=True, help="Trusted digest from the matching Actions artifact")
    parser.add_argument("--negative", action="store_true", help="also run rejection tests")
    args = parser.parse_args()
    if not re.fullmatch(r"(sha256:)?[a-f0-9]{64}", args.sha256):
        parser.error("invalid SHA-256 digest")
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp) / "inputs"
        render(root)
        tool = root / "display" / ("test-verify.py" if args.negative else "verify.py")
        return subprocess.call([sys.executable, "-IB", tool, args.zip, "--sha256",
                                args.sha256.removeprefix("sha256:")])


if __name__ == "__main__":
    sys.exit(main())
