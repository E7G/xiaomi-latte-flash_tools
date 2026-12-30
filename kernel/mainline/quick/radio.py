#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prepare only the two board radio files in a new directory. Never install."""
import argparse
import hashlib
import os
from pathlib import Path
import runpy
import stat
from urllib.parse import quote
from urllib.request import urlopen

BASE = Path(__file__).resolve().parents[1]
REV = "785e54aeaabd9ff33d748ec4307823cddcbe32b4"
SIZES = {"brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt": 3099, "BCM4356A2.hcd": 64031}
BRCM = "usr/lib/firmware/brcm/"


def pins():
    manifest = runpy.run_path(str(BASE / "support.py"))
    files = [(n, h) for n, d, h in manifest["FILES"] if d == BRCM]
    if (manifest["REV"] != REV or len(files) != 2 or set(dict(files)) != set(SIZES)
            or dict(files) != runpy.run_path(str(BASE / "quick/check.py"))["PINS"]):
        raise ValueError("无线文件清单或版本不匹配")
    return dict(files)


def collect(local):
    data = {}
    for name, digest in pins().items():
        limit = SIZES[name] + 1
        if local is None:
            url = f"https://raw.githubusercontent.com/E7G/linux_latte/{REV}/fix_file/{quote(name)}"
            with urlopen(url, timeout=45) as response:
                body = response.read(limit)
        else:
            path = local / name
            if not stat.S_ISREG(path.lstat().st_mode):
                raise ValueError(f"不是普通文件：{name}")
            with path.open("rb") as source:
                body = source.read(limit)
        if len(body) != SIZES[name] or hashlib.sha256(body).hexdigest() != digest:
            raise ValueError(f"大小或 SHA-256 不符：{name}")
        data[BRCM + name] = body
    return data


def prepare(out, local):
    if out.exists() or out.is_symlink():
        raise ValueError("只接受不存在的新目录")
    data = collect(local)
    # Validate both inputs before creating anything. An existing path, even
    # one created during download, must never be used as the destination.
    out.mkdir(mode=0o700)
    (out / BRCM).mkdir(parents=True)
    sums = []
    for rel, body in sorted(data.items()):
        with (out / rel).open("xb") as f:
            f.write(body)
        sums.append(f"{hashlib.sha256(body).hexdigest()}  {rel}\n")
    with (out / "SHA256SUMS").open("x", encoding="ascii", newline="\n") as f:
        f.writelines(sums)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("new_directory", type=Path)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--local", type=Path, metavar="FIX_FILE")
    group.add_argument("--download", action="store_true")
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("请用普通用户运行，不要加 sudo")
    try:
        prepare(args.new_directory, args.local)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    print(f"已核验 Wi-Fi 板级 NVRAM、蓝牙 0268，未安装：{args.new_directory}")
    print("不含 Wi-Fi .bin 主固件。先检查现有驱动和固件；不要覆盖已有文件或改用通用文件名。")


if __name__ == "__main__":
    main()
