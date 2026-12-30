#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline triage for the Mi Pad 2 eMMC + Btrfs layout. Never source .config."""
import gzip
from pathlib import Path
import re
import subprocess
import sys
import zlib

CORE = ("X86_64", "DMI", "ACPI", "PCI", "EFI", "EFI_STUB", "BLK_DEV_INITRD")
ROOT = {
    "MMC": "mmc_core", "MMC_BLOCK": "mmc_block",
    "MMC_SDHCI": "sdhci", "MMC_SDHCI_ACPI": "sdhci-acpi", "BTRFS_FS": "btrfs",
}
DEVICES = {
    "显示": "DRM_I915 BACKLIGHT_CLASS_DEVICE",
    "触屏外置方案": "I2C_DESIGNWARE_PLATFORM PINCTRL_CHERRYVIEW GPIOLIB I2C_HID_OF HID_MULTITOUCH INPUT_EVDEV",
    "临时模块装卸": "MODULES MODULE_UNLOAD",
    "电量计板级枚举": "X86_ANDROID_TABLETS PWM_LPSS_PLATFORM BATTERY_BQ27XXX_I2C",
    "充电器": "INTEL_SOC_PMIC_CHTWC I2C_CHT_WC CHARGER_BQ25890",
    "Wi-Fi": "BRCMFMAC BRCMFMAC_PCIE",
    "蓝牙": "SERIAL_8250_DW SERIAL_DEV_BUS SERIAL_DEV_CTRL_TTYPORT BT_HCIUART BT_HCIUART_SERDEV BT_HCIUART_BCM",
    "加速度计": "INTEL_ISH_HID HID_SENSOR_HUB HID_SENSOR_ACCEL_3D",
    "板载音频": "SND_SOC_RT5659 SND_SOC_INTEL_CHT_BSW_RT5659_MACH",
    "USB 串口": "USB_DWC3 USB_DWC3_PCI USB_DWC3_DUAL_ROLE USB_CONFIGFS USB_CONFIGFS_ACM",
}


def config(path):
    if not path.is_file():
        raise ValueError("需要普通文件或 /proc/config.gz")
    with path.open("rb") as stream:
        compressed = stream.read(2) == b"\x1f\x8b"
    limit = 2 << 20
    with (gzip.open if compressed else open)(path, "rb") as stream:
        data = stream.read(limit + 1)
    if len(data) > limit or b"\0" in data:
        raise ValueError("配置文件过大或格式错误")
    lines = data.decode().splitlines()
    headers = [s for s in lines if s.startswith("# Linux/")]
    match = re.fullmatch(r"# Linux/x86(?:_64)? (7\.4\.\d+|7\.3\.11-arch1|7\.2\.15) Kernel Configuration",
                         headers[0]) if len(headers) == 1 else None
    if (not match or "# Automatically generated file; DO NOT EDIT." not in lines[:4]
            or "# end of Kernel hacking" not in lines):
        raise ValueError("需要完整解析的 7.4.x、Arch 7.3.11-arch1 或 7.2.15 x86 配置，不是 defconfig")
    values = {}
    for line in lines:
        entry = re.fullmatch(r"CONFIG_(\w+)=(.+)|# CONFIG_(\w+) is not set", line)
        if entry:
            key = entry[1] or entry[3]
            if key in values:
                raise ValueError("配置项重复：" + key)
            values[key] = entry[2] or "n"
    if values.get("X86_64") != "y" or not values.get("CC_VERSION_TEXT"):
        raise ValueError("不是 x86_64 完整配置")
    if values.get("MODULES") != "y" and "m" in values.values():
        raise ValueError("模块化配置与 CONFIG_MODULES 冲突")
    return match[1], values


def early_modules(values):
    required = [name for key, name in ROOT.items() if values.get(key) == "m"]
    if values.get("MMC_BLOCK") == "m" and values.get("RPMB") == "m":
        required.append("rpmb-core")
    return required


def inspect_image(image, release, required):
    if not image.is_file():
        raise ValueError("没有找到 initramfs")
    # List the main archive only. Do not extract, run init or source embedded config.
    result = subprocess.run(["lsinitcpio", "--cpio", "-l", str(image.resolve(strict=True))],
                            stdout=subprocess.PIPE, check=True, timeout=45)
    return check_paths(result.stdout.decode().splitlines(), release, required)


def check_paths(lines, release, required):
    names = {}
    init = False
    for raw in lines:
        path = raw.removeprefix("./")
        if any(part in ("", ".", "..") for part in path.split("/")):
            continue
        if path == "init":
            if init:
                raise ValueError("主归档中 init 重复")
            init = True
        match = re.fullmatch(r"(?:usr/)?lib/modules/([^/]+)/(?:[\w.+-]+/)*([\w-]+)\.ko(?:\.(?:zst|xz|gz))?", path)
        if match and match[1] == release:
            key = match[2].replace("-", "_")
            names[key] = names.get(key, 0) + 1
    if not init:
        raise ValueError("主归档中没有 init")
    return [name for name in required if names.get(name.replace("-", "_")) != 1]


def audit(args):
    if len(args) not in (1, 3):
        raise ValueError("用法：./mipad2 config CONFIG [KERNEL_RELEASE INITRAMFS]")
    version, values = config(Path(args[0]))
    if len(args) == 3:
        release = args[1]
        if not re.fullmatch(re.escape(version) + r"(?:[-+][A-Za-z0-9_.+-]*)?", release):
            raise ValueError("目标内核版本与配置头不符")
    print(f"小米平板 2 | Linux {version} | 按 UEFI + initramfs + 内置 eMMC 上的 Btrfs 检查")
    print("仅检查部分配置和可选的归档路径，不验证模块内容、全部依赖、启动项或实机可用性。")
    missing = [key for key in CORE if values.get(key) != "y"]
    missing += [key for key in ROOT if values.get(key) not in ("y", "m")]
    required = early_modules(values)
    if values.get("MMC_BLOCK") == "y" and values.get("RPMB") == "m":
        raise ValueError("内置 MMC_BLOCK 与模块化 RPMB 冲突，请检查解析后的配置")
    if missing:
        print("启动路径缺项：" + " ".join("CONFIG_" + key for key in missing))
    if required:
        print("initramfs 需包含以下模块和依赖：" + " ".join(required))
    elif not missing:
        print("eMMC 和 Btrfs 关键驱动均内置。")
    for group, keys in DEVICES.items():
        absent = [f"CONFIG_{key}" for key in keys.split() if values.get(key) not in ("y", "m")]
        if absent:
            print(f"{group}：未启用或源码无此选项：" + " ".join(absent))
    if values.get("MODULE_SIG_FORCE") == "y":
        print("内核强制模块签名，不能直接加载未签名的外置模块。")
    if missing:
        return 1
    if len(args) == 3:
        bad = inspect_image(Path(args[2]), release, required)
        if bad:
            print(f"主归档 {release} 缺少或重复：" + " ".join(bad))
            return 1
        print("主归档找到 init 和所列必需模块的唯一路径。" if required else
              "主归档找到 init；关键驱动内置，无法据此核实归档版本。")
    elif required:
        print("未检查 initramfs。请再提供目标内核完整版本和对应的镜像路径。")
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(audit(sys.argv[1:]))
    except (ValueError, OSError, EOFError, zlib.error, subprocess.SubprocessError) as exc:
        print(f"无法检查：{exc}", file=sys.stderr)
        sys.exit(2)
