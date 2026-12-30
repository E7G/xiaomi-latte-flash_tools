#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Read-only overview for an already booted Mi Pad 2. Never use sudo here."""
import gzip
import hashlib
import os
from pathlib import Path
import re
import selectors
import subprocess
import sys
import time
import zlib

BASE = Path(__file__).resolve().parents[1]
NVRAM = "brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt"
HCD = "BCM4356A2.hcd"
PINS = {
    NVRAM: "df28d50cf453d3e13a4125a2b2f80ffa48207e9562729edefdf30aa40e91d73d",
    HCD: "a0043d2b08feca9541c72ddff7a14bd4a8811151aa0a1a19df575019cf608ca6",
}
ENV = {"PATH": "/usr/bin:/bin", "LC_ALL": "C"}


def read(path):
    try:
        return path.read_text().rstrip("\n")
    except (OSError, UnicodeError):
        return ""


def compression(root):
    try:
        with gzip.open(root / "proc/config.gz", "rb") as f:
            config = f.read(2 << 20).splitlines()
    except (OSError, EOFError, zlib.error):
        return None
    return [suffix for option, suffix in (("ZSTD", ".zst"), ("XZ", ".xz"))
            if f"CONFIG_FW_LOADER_COMPRESS_{option}=y".encode() in config]


def unpack(path, suffix):
    # Only the two small board assets need comparison. Bound the output and
    # the entire wait, including a stream that produces no bytes.
    tool = {".zst": "zstd", ".xz": "xz"}[suffix]
    with subprocess.Popen([tool, "-dc", "--", path], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          env=ENV) as proc, selectors.DefaultSelector() as selector:
        try:
            selector.register(proc.stdout, selectors.EVENT_READ)
            end = time.monotonic() + 5
            data = bytearray()
            while len(data) <= 65536:
                if time.monotonic() >= end or not selector.select(end - time.monotonic()):
                    raise TimeoutError
                chunk = os.read(proc.stdout.fileno(), 65537 - len(data))
                if not chunk:
                    if proc.wait(timeout=max(0, end - time.monotonic())):
                        return None
                    break
                data.extend(chunk)
            return data
        finally:
            if proc.poll() is None:
                proc.kill()


def matches(path, name, suffix):
    if name not in PINS:
        return "存在，未核验版本"
    try:
        if suffix:
            data = unpack(path, suffix)
            if data is None:
                return "解压失败"
        else:
            with path.open("rb") as f:
                data = f.read(65537)
    except (OSError, subprocess.SubprocessError):
        return "未能核验"
    return "匹配项目版本" if hashlib.sha256(data).hexdigest() == PINS[name] else "与项目版本不同，不覆盖"


def firmware(root, release, name):
    # firmware_loader tries every directory before advancing to the next suffix.
    fw = root / "lib/firmware"
    override = read(root / "sys/module/firmware_class/parameters/path")
    if override and not override.startswith("/"):
        return "自定义固件目录，需人工核对"
    paths = [root / override.lstrip("/")] if override else []
    paths += [fw / "updates" / release, fw / "updates", fw / release, fw]
    supported = compression(root)
    for suffix in [""] + ([".zst", ".xz"] if supported is None else supported):
        for directory in paths:
            path = directory / "brcm" / (name + suffix)
            try:
                if not path.is_file():
                    continue
                if path.stat().st_size == 0:
                    return "发现空文件，需核查固件优先级"
            except OSError:
                continue
            result = matches(path, name, suffix)
            if suffix and supported is None:
                result += "，未确认内核解压支持"
            return result
    return "未找到可用文件"


def wifi(root):
    found = [p for p in (root / "sys/bus/pci/devices").glob("*")
             if read(p / "vendor") == "0x14e4" and read(p / "device") == "0x43ec"]
    if len(found) != 1:
        return "未找到唯一的 BCM4356 PCI 设备"
    dev = found[0]
    if not (dev / "driver").is_symlink() or (dev / "driver").resolve().name != "brcmfmac":
        return "未绑定 brcmfmac"
    if not any((p / "wireless").is_dir() or (p / "phy80211").exists() for p in (dev / "net").glob("*")):
        return "已绑定，未找到无线接口"
    return "板载无线接口已注册（未测试联网）"


def inspect(label, script, *args):
    try:
        result = subprocess.run(["/bin/sh", BASE / script, *args], env=ENV, capture_output=True,
                                timeout=12, text=True, errors="replace")
    except (OSError, subprocess.TimeoutExpired):
        print(f"{label}：检查未完成")
        return
    info = (result.stdout + result.stderr).strip()
    print(f"{label} [{result.returncode}]：{info or '未返回详细结果'}")
    if result.returncode == 2 and info.startswith("CANDIDATE:"):
        if script == "touch/check.sh":
            print("  先看 touch/README.md；只需构建外置模块，不必重编内核。")
        elif script == "backlight/check.sh":
            print("  已有 BL02 但未绑定；参见 backlight/README.md，可只编译临时背光模块。")
        elif script == "bluetooth/check.sh":
            print("  先核对 UART 资源和配置；参见 bluetooth/README.md。")
    if result.returncode == 0 and info.startswith("Eligible:"):
        print(f"  可选规则：参见 {Path(script).parent}/README.md。")


def main(root, machine, release):
    dmi = root / "sys/class/dmi/id"
    if (machine != "x86_64" or read(dmi / "sys_vendor") != "Xiaomi Inc"
            or read(dmi / "product_name") != "Mipad2"):
        sys.exit("未确认是小米平板 2，停止检查。")
    if not re.fullmatch(r"7\.(?:4(?:[.-][A-Za-z0-9_.+-]+)?|3\.11-arch1-2|2\.15-mipad2-integrated-lpat31)", release):
        sys.exit("仅检查 7.4、Arch 7.3.11-arch1-2 或 LPAT31。")
    print(f"Mi Pad 2 | {release} | 只读检查，不代表已通过实机验收")
    inspect("触屏", "touch/check.sh")
    inspect("屏幕背光", "backlight/check.sh")
    if release in ("7.4.0-mipad2-ml1", "7.4.0-mipad2-ml2", "7.4.0-mipad2-map1", "7.3.11-arch1-2"):
        inspect("下边框三键", "navkeys/navkeys.sh", "check")
    else:
        print("下边框三键：当前版本不适用此规则")
    if release.startswith("7.4") and "mipad2" not in release:
        inspect("自动旋转", "sensors/accel.sh", "check")
    else:
        print("自动旋转：跳过原版 7.4 专用的方向规则")
    inspect("蓝牙", "bluetooth/check.sh")
    print("Wi-Fi：" + wifi(root))
    for name in ("brcmfmac4356-pcie.bin", NVRAM, HCD):
        print(f"  {name}：{firmware(root, release, name)}")
    print("上述固件仅检查磁盘上的文件，不代表本次启动实际加载的内容。")


if __name__ == "__main__":
    if len(sys.argv) != 1 or not os.geteuid():
        sys.exit("请用普通用户运行 python3 -IB kernel/mainline/quick/check.py")
    main(Path("/"), os.uname().machine, os.uname().release)
