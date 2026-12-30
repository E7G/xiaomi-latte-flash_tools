#!/usr/bin/env python3
"""Prepare optional non-kernel board data separately, never write into /usr."""
import argparse
import hashlib
from pathlib import Path
import tempfile
from urllib.parse import quote
from urllib.request import urlopen

REV = "785e54aeaabd9ff33d748ec4307823cddcbe32b4"
UCM = "usr/share/alsa/ucm2/conf.d/cht-bsw-rt5659/"
FILES = [
    ("brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt", "usr/lib/firmware/brcm/", "df28d50cf453d3e13a4125a2b2f80ffa48207e9562729edefdf30aa40e91d73d"),
    ("BCM4356A2.hcd", "usr/lib/firmware/brcm/", "a0043d2b08feca9541c72ddff7a14bd4a8811151aa0a1a19df575019cf608ca6"),
    ("shisp_2401a0_v21.bin", "usr/lib/firmware/intel/ipu/", "e89359f4e4934c410c83d525e283f34c5fcce9cb5caa75ad8a32d66d3842d95c"),
    ("packages/mipad2-camera-support/mipad2-camera.conf", "etc/modules-load.d/", "24ec8d75a934dc6554891ca955b4eacd2b15321a820091f6ca2d9d8be25a3464"),
    ("packages/mipad2-alsa-ucm/HiFi.conf", UCM, "8b5c8e091482ae4b2fe7131eb45fdfc5af30c8c1718da0446de85cc8829305d3"),
    ("packages/mipad2-alsa-ucm/cht-bsw-rt5659.conf", UCM, "33f9b821adfd75a1a667b415fa692af64e2fabba9e418638af2d8bb2a01498a5"),
    ("packages/mipad2-alsa-ucm/BypassAmplifiers.conf", UCM, "682be353f25e538f79dbcf5d1dca9f88ffaf25235a74c7333937d8bf4d14a31e"),
    ("packages/mipad2-alsa-ucm/FactoryAmplifiers.conf", UCM, "78f7e0a2cb33ae1cd6a9212a74194d78a16baf3986a486578fcc957d3e4c74b5"),
]


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--local", type=Path, help="existing linux_latte/fix_file directory")
    args = p.parse_args()
    data = {}
    for name, directory, expected in FILES:
        if args.local:
            content = (args.local / name).read_bytes()
        else:
            url = f"https://raw.githubusercontent.com/E7G/linux_latte/{REV}/fix_file/{quote(name)}"
            with urlopen(url, timeout=90) as response:
                content = response.read(16 * 1024 * 1024)
        if hashlib.sha256(content).hexdigest() != expected:
            raise SystemExit(f"Wrong digest: {name}")
        data[directory + Path(name).name] = content
    root = Path(tempfile.mkdtemp(prefix="latte-support-", dir=Path.cwd()))
    for rel, content in data.items():
        (root / rel).parent.mkdir(parents=True, exist_ok=True)
        (root / rel).write_bytes(content)
    print(f"Verified {len(data)} files, not installed: {root}")


if __name__ == "__main__":
    main()
