#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Run the pinned linux_latte audio tests against AUD1 in a private directory."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
from urllib.request import urlopen

BASE = Path(__file__).resolve().parents[1]
REV = "785e54aeaabd9ff33d748ec4307823cddcbe32b4"
TESTS = {
    "mipad2-rt5659-i2s-pll-test.py": "7a7e58aa762b77587f9ee08c1098e299c5afb5008ec88894f4c9c0774d8a5736",
    "mipad2-rt5659-jack-host-test.py": "c0daf52e76bb9e02fe23fa92af5f7395e8b5d2c52609f63aba5409680c00432d",
    "mipad2-rt5659-jack-io-host-test.py": "c7d83444714d91e8e3983837c9699e637418775cfa55a58868fbea0b927428a7",
    "mipad2-ucm-real-parser-test.py": "1473ee0572778ddb631df0441f3bd30867cdf1aa11b102161b9cbc4ecf9adbce",
    "fixtures/mipad2-ucm-ctl-ext.c": "487f0a93d3ae4860ccef1a85631c0b2fdc46d0eeb07fbfd8f9e9b5e2e05b16b0",
    "fixtures/mipad2-ucm-sequence-runner.c": "e41b8759e8e04a2c3bf370b5efc1638b63cbf8b93778c0e0963603c4fc53259b",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tree", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--local", type=Path, help="offline linux_latte/fix_file")
    parser.add_argument("--alsa-root", type=Path, help="extracted Arch alsa-lib package")
    args = parser.parse_args()
    if not os.geteuid():
        parser.error("Run as a regular user")
    support = runpy.run_path(str(BASE / "support.py"))
    pins = {"tests/" + name: digest for name, digest in TESTS.items()}
    profiles = {name: sha for name, dest, sha in support["FILES"] if dest == support["UCM"]}
    if len(profiles) != 4 or support["REV"] != REV:
        sys.exit("Unexpected UCM manifest")
    pins.update(profiles)
    # Check production files before the fixtures extract their functions.
    board = {path: digest for digest, path in (row.split("  ", 1)
                                               for row in (BASE / "patched.sha256").read_text().splitlines())}
    board["sound/soc/codecs/rt5659.h"] = "c3b17825330eaab96a9292a2bc055a3183edd5fdd80d1adf1a90ba0f2bca2563"
    files = ["sound/soc/codecs/rt5659.h", "sound/soc/codecs/rt5659.c", "sound/soc/intel/boards/cht_bsw_rt5659.c"]
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        for name in files:
            data = (args.tree / name).read_bytes()
            if hashlib.sha256(data).hexdigest() != board[name]:
                sys.exit(f"Unexpected audio source: {name}")
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).write_bytes(data)
        for name, digest in pins.items():
            if args.local:
                data = (args.local / name).read_bytes()
            else:
                url = f"https://raw.githubusercontent.com/E7G/linux_latte/{REV}/fix_file/{name}"
                with urlopen(url, timeout=30) as response:
                    data = response.read(65537)
            if hashlib.sha256(data).hexdigest() != digest:
                sys.exit(f"Changed input: {name}")
            file = root / "fix_file" / name
            file.parent.mkdir(exist_ok=True, parents=True)
            file.write_bytes(data)
        args.out.mkdir(mode=0o700)
        env = dict(os.environ, CC="clang", MIPAD2_KERNEL_SOURCE=str(root))
        for name in TESTS:
            if not name.endswith(".py"):
                continue
            cmd = [sys.executable, "-IB", root / "fix_file/tests" / name]
            ucm = name == "mipad2-ucm-real-parser-test.py"
            if ucm and args.alsa_root:
                cmd.extend(["--alsa-root", args.alsa_root.resolve(strict=True), "--libdir", "usr/lib"])
            log = subprocess.check_output(cmd, env=env, cwd=root, timeout=90)
            (args.out / (name[:-3] + (".json" if ucm else ".txt"))).write_bytes(log)
            if not ucm:
                print(log.decode().strip())
                continue
            result = json.loads(log)
            cases = result["cases"]
            if (len(cases) != 17 or not all(c["passed"] for c in cases)
                    or {c["layout"] for c in cases if not c["exit_code"]} != {"modern", "legacy", "both", "factory"}
                    or sum(c["partial_or_unknown_rejected_before_writes"] for c in cases) != 13
                    or not result["wrong_channel_mutation_detected"]
                    or not result["wrong_factory_profile_mutation_detected"]
                    or result["profile_sha256"] != {Path(k).name: h for k, h in profiles.items()}):
                sys.exit("Unexpected UCM outcome")
            print("PASS: real ALSA parser, 4 accepted, 13 refused before writes, both mutations detected")


if __name__ == "__main__":
    main()
