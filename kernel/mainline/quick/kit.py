#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Package the stock-kernel path only. No tree walks, downloads or binaries."""
import argparse
import gzip
from hashlib import sha256
from io import BytesIO
from pathlib import Path
import tarfile

ROOT = Path(__file__).resolve().parents[1]
NAME = "mipad2-mainline-kit"
PREFIX = "kernel/mainline/"
FILES = (
    "quick/config.py", "quick/check.py", "quick/radio.py", "quick/build.sh", "quick/compose.sh", "quick/exact.sha256",
    "support.py", "navkeys/navkeys.sh", "navkeys/61-mipad2-navkeys-74.rules",
    "sensors/accel.sh", "sensors/78-mipad2-accel.rules", "sensors/compass-7.4.patch",
    "bluetooth/check.sh", "bluetooth/bcm2e9c.patch",
    "gauge/prepare.sh", "gauge/discharge.patch", "gauge/enum/prepare.sh",
    "gauge/enum/anf1.patch", "tests/mipad2-bq27520-status-test.py",
    "touch/frames/ftsc-size.patch",
    "touch/check.sh", "touch/try.sh", "touch/build.sh", "touch/module/Makefile",
    "touch/module/latte-touch.c", "backlight/check.sh", "backlight/try.sh",
    "backlight/build.sh", "backlight/module/Makefile", "backlight/module/latte-bl.c",
)
# Stop before the developer-only instructions. Keep the user-facing steps offline.
DOCS = {
    "touch": "## 本地复现", "backlight": "## 复现（仅虚拟机）",
    "navkeys": "TG2 在构建机上另测", "sensors": "## 开发者复现（仅虚拟机）",
    "bluetooth": "## 可复现实验", "audio": "## 构建独立候选 AUD1（不是安装程序）",
    "gauge": "## 依据与复现", "gauge/enum": "## 重现测试",
    "touchguard": "## 从仓库根目录复现", "quick": "## 验证范围",
}
UPSTREAM = ("https://github.com/E7G/xiaomi-latte-flash_tools/blob/"
            "18fc2ca752274595ae484342f1831cdeaddb385e/kernel/mainline/")


def source(name):
    path = ROOT / name
    if path.resolve(strict=True) != path or not path.is_file():
        raise ValueError(name)
    data = path.read_bytes()
    if b"\r" in data or b"\0" in data:
        raise ValueError(f"expected LF source: {name}")
    return data


def manifest(files):
    return "".join(f"{sha256(files[p]).hexdigest()}  {p}\n" for p in sorted(files)).encode()


def payload():
    files = {PREFIX + p: source(p) for p in FILES}
    readme = source("quick/KIT.md").replace(b"](../", b"](kernel/mainline/")
    files.update({"mipad2": source("quick/mipad2"), "README.md": readme,
                  "COPYING": source("quick/COPYING")})
    for folder, marker in DOCS.items():
        path = folder + "/README.md"
        text, found, _ = source(path).decode().partition("\n" + marker)
        if not found:
            raise ValueError(f"missing section in {path}")
        text = text.replace("](../patches/", "](" + UPSTREAM + "patches/")
        if folder == "quick":
            text = text.replace("](../README.md)", "](../../../README.md)")
        if folder == "audio":
            text = text.replace("](../README.md)", "](" + UPSTREAM + "README.md)")
        files[PREFIX + path] = (text.rstrip() + "\n").encode()
    files["SHA256SUMS"] = manifest(files)
    return files


def package(files):
    buf = BytesIO()
    with gzip.GzipFile(filename="", fileobj=buf, mode="wb", mtime=0, compresslevel=9) as gz:
        with tarfile.open(mode="w", fileobj=gz, format=tarfile.USTAR_FORMAT) as tar:
            for path, data in sorted(files.items()):
                info = tarfile.TarInfo(NAME + "/" + path)
                info.size = len(data)
                info.mode = 0o755 if path == "mipad2" else 0o644
                tar.addfile(info, BytesIO(data))
    return buf.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("new_directory", type=Path)
    out = parser.parse_args().new_directory
    filename = NAME + ".tar.gz"
    data = package(payload())
    sums = manifest({filename: data})
    out.mkdir(mode=0o700)
    (out / filename).write_bytes(data)
    (out / (filename + ".sha256")).write_bytes(sums)
    print(sums.decode(), end="")


if __name__ == "__main__":
    main()
