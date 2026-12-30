#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Read-only overview for an already booted Mi Pad 2. Never use sudo here."""
import gzip
import hashlib
import os
from pathlib import Path
import re
import runpy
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
# Other releases may ship different valid blobs.
ARCH_RADIO = {
    "brcmfmac4356-pcie.bin": "ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2",
    "brcmfmac4356-pcie.clm_blob": "8107aa3926c7a4ec35d8a0c508d5b563fa8b0b4a146aa912d6f3b2b4c06c1e4f",
}
MACHINE = "cht-bsw-rt5659"
UCM = Path("usr/share/alsa/ucm2/conf.d") / MACHINE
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


def unpack(path, suffix, limit):
    # Read via stdin: zstd can skip symlinks supplied as filenames.
    # Bound the output and time, including a stream producing no bytes.
    tool = {".zst": "zstd", ".xz": "xz"}[suffix]
    with (path.open("rb") as source,
          subprocess.Popen([tool, "-dc"], stdin=source, stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, env=ENV) as proc,
          selectors.DefaultSelector() as selector):
        try:
            selector.register(proc.stdout, selectors.EVENT_READ)
            end = time.monotonic() + 5
            data = bytearray()
            while len(data) <= limit:
                if time.monotonic() >= end or not selector.select(end - time.monotonic()):
                    raise TimeoutError
                chunk = os.read(proc.stdout.fileno(), limit + 1 - len(data))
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
    # Mi Pad 2 installations may have a board alias pointing at Cypress.
    # Compare with the same reference, never infer that another build is bad.
    reference = name.replace(".Xiaomi Inc-Mipad2.bin", ".bin")
    if name not in PINS and reference not in ARCH_RADIO:
        return "存在，未核验版本"
    limit = (1 << 20) if reference in ARCH_RADIO else 65536
    try:
        if suffix:
            data = unpack(path, suffix, limit)
            if data is None:
                return "解压失败"
        else:
            with path.open("rb") as f:
                data = f.read(limit + 1)
    except (OSError, subprocess.SubprocessError):
        return "未能核验"
    digest = hashlib.sha256(data).hexdigest()
    if reference in ARCH_RADIO:
        return ("匹配 Arch 20261019-1" if digest == ARCH_RADIO[reference] else
                "与 Arch 参考包不同，不代表损坏，不覆盖")
    return "匹配项目版本" if digest == PINS[name] else "与项目版本不同，不覆盖"


def firmware(root, release, name, vendor="brcm"):
    # firmware_loader tries every directory before advancing to the next suffix.
    fw = root / "lib/firmware"
    override = read(root / "sys/module/firmware_class/parameters/path")
    if override and not override.startswith("/"):
        return "自定义固件目录，需人工核对"
    paths = [root / override.lstrip("/")] if override else []
    paths += [fw / "updates" / release, fw / "updates", fw / release, fw]
    supported = compression(root)
    dangling = False
    for suffix in [""] + ([".zst", ".xz"] if supported is None else supported):
        for directory in paths:
            path = directory / vendor / (name + suffix)
            try:
                if not path.is_file():
                    if path.is_symlink() and not path.exists():
                        dangling = True
                    continue
                if path.stat().st_size == 0:
                    return "发现空文件，需核查固件优先级"
            except OSError:
                continue
            result = matches(path, name, suffix)
            if suffix and supported is None:
                result += "，未确认内核解压支持"
            return result
    return "断开的固件链接，检查目标文件" if dangling else "未找到可用文件"


def radio_files(root, release):
    # brcmfmac first asks for each complete DMI-specific name (including
    # .bin), then tries the generic name. These are on-disk candidates,
    # never proof of which file the device used. Report both if present.
    prefix = "brcmfmac4356-pcie"
    board_bin = NVRAM.removesuffix(".txt") + ".bin"
    generic_bin = prefix + ".bin"
    generic_txt = prefix + ".txt"
    clm = prefix + ".clm_blob"
    override = root / "sys/module/brcmfmac/parameters/alternative_fw_path"
    try:
        custom = bool(override.read_text().strip())
    except FileNotFoundError:
        custom = False
    except (OSError, UnicodeError):
        custom = None
    if custom:
        print("  brcmfmac 已指定其他目录，下列只检查标准文件名。")
    elif custom is None:
        print("  普通用户无法读取 brcmfmac 路径参数，下列只检查标准文件名。")
    reports = {n: firmware(root, release, n) for n in
               (board_bin, generic_bin, clm, NVRAM, generic_txt, HCD)}
    missing = "未找到可用文件"
    for name, status in reports.items():
        if name in (board_bin, generic_txt) and status == missing:
            continue
        print(f"  {name}：{status}")
    if reports[board_bin] == reports[generic_bin] == missing:
        print("  未见 Wi-Fi 主固件，先核对发行版的 Broadcom 固件；板级 NVRAM 不能代替 .bin。")
    if any(reports[n].startswith("断开") for n in (generic_bin, clm)):
        print("  Arch 的 brcm 链接依赖同包的 cypress 目录；不要只提取 brcm 子目录。")
    if reports[NVRAM] == missing and reports[generic_txt] != missing:
        print("  通用 .txt 不能确认是本机校准文件，不要直接改名。")
    if missing in (reports[NVRAM], reports[HCD]):
        print("  缺少板级参考文件，可在另一台电脑用 mipad2 radio 准备，见 bluetooth/README.md。")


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


def linked(path, target):
    try:
        return path.is_symlink() and path.samefile(target)
    except OSError:
        return False


def missing_gauge(root, release):
    bus = root / "sys/bus"
    clients = bus / "i2c/devices"
    board = clients / "i2c-bq27520"
    generic = list(clients.glob("i2c-TXN27520:*"))
    devices = list((bus / "acpi/devices").glob("TXN27520:*"))
    if len(generic) > 1 or (generic and board.exists()) or len(devices) > 1:
        return "发现多个电量计候选，先核对设备归属，不要重复创建设备"
    if board.exists():
        return "已有板级 i2c-bq27520，请检查 bq27xxx_battery_i2c 绑定和探测日志，不要重复创建设备"
    if len(devices) == 1:
        node = devices[0]
        if (read(node / "hid"), read(node / "path")) == ("TXN27520", r"\_SB_.PCI0.I2C1.ANF1"):
            status = read(node / "status")
            if (status == "15" and generic and generic[0].name == "i2c-" + node.name
                    and linked(generic[0] / "firmware_node", node)
                    and not (generic[0] / "driver").is_symlink()):
                msg = "ANF1 已创建未绑定的 TXN27520；不要重复创建设备"
                if release in ("7.4.0", "7.3.11-arch1-2"):
                    msg += "。查日志是否有 bq27520 at 0x55 (-16)，见 gauge/enum/README.md"
                return msg
            if status == "0" and not generic:
                return "固件隐藏 ANF1；检查原版 x86_android_tablets、PWM 和 I²C1 探测日志，不要强制启用 ACPI 节点"
    if generic:
        return "发现 TXN27520，但没有 bq27520 电池；检查 I²C 绑定，不要重复创建设备"
    return "未找到 bq27520 电池，先检查板级枚举；状态补丁不负责创建设备"


def charger_snapshot(root, supplies):
    chargers = [p for p in supplies.glob("bq25890-charger-*")
                if re.fullmatch(r"bq25890-charger-[0-9]+", p.name)]
    if len(chargers) != 1:
        return None
    node = chargers[0]
    if (not linked(node / "device/driver", root / "sys/bus/i2c/drivers/bq25890-charger")
            or read(node / "type") != "USB" or read(node / "model_name") != "BQ25890"):
        return None
    online = read(node / "online")
    # Stock 7.4 may have no usb_type. Never derive it from an input limit.
    types = read(node / "usb_type") if online == "1" else ""
    return node.name, online, types


def selected_usb_type(types):
    tokens = types.split()
    selected = [t for t in tokens if t.startswith("[") and t.endswith("]")]
    if len(selected) != 1:
        return ""
    kind = selected[0][1:-1]
    tokens[tokens.index(selected[0])] = kind
    if len(tokens) != len(set(tokens)) or not set(tokens) <= {"Unknown", "SDP", "CDP", "DCP"}:
        return ""
    return kind if kind != "Unknown" else ""


def net_flow(microamps):
    if microamps > 0:
        return "净充电"
    if microamps < 0:
        return "净放电"
    return "净电流为零"


def battery(root, release=None):
    supplies = root / "sys/class/power_supply"
    gauges = [p for p in supplies.glob("bq27520-*") if re.fullmatch(r"bq27520-[0-9]+", p.name)]
    if not gauges:
        return missing_gauge(root, release)
    if len(gauges) != 1 or read(gauges[0] / "type") != "Battery":
        return "电量计身份不明确，不判断充放电状态"
    gauge = gauges[0]
    if not linked(gauge / "device/driver", root / "sys/bus/i2c/drivers/bq27xxx-battery"):
        return "未确认 bq27xxx 电量计驱动绑定"
    charger = charger_snapshot(root, supplies)
    online, types = charger[1:] if charger else ("", "")
    status, capacity = read(gauge / "status"), read(gauge / "capacity")
    current = read(gauge / "current_now")
    if (status not in ("Full", "Charging", "Not charging", "Discharging")
            or not re.fullmatch(r"[0-9]{1,3}", capacity) or int(capacity) > 100
            or not re.fullmatch(r"-?[0-9]{1,9}", current)):
        return "未获得完整的电量计快照"
    microamps = int(current)
    again = read(gauge / "current_now")
    if (read(gauge / "status") != status or charger_snapshot(root, supplies) != charger
            or not re.fullmatch(r"-?[0-9]{1,9}", again)
            or net_flow(microamps) != net_flow(int(again))):
        return "采样时供电状态变化或读数不完整，请稍后再查"
    source = {"0": "外部供电离线", "1": "外部供电在线"}.get(online, "外部供电状态未知")
    if online == "1":
        kind = selected_usb_type(types)
        source += f"（驱动报告 {kind}）" if kind else "（USB 类型未知）"
    line = f"{capacity}% | {status} | 电池{net_flow(microamps)} {microamps / 1000:g} mA | {source}"
    if status == "Full" and microamps < 0:
        line += "；满电标志与负电流并存，请复查，见 gauge/README.md"
    return line


def audio(root):
    # Never assume :00/:01, card0, or that an HDMI card belongs to this codec.
    bus = root / "sys/bus"
    board = bus / "platform/devices" / MACHINE
    cards = [c.name for c in (root / "sys/class/sound").glob("card[0-9]*")
             if re.fullmatch(r"card[0-9]+", c.name) and linked(c / "device", board)]
    if cards:
        if len(cards) != 1 or not linked(board / "driver", bus / "platform/drivers" / MACHINE):
            return "声卡归属不明确，请检查平台驱动"
        return f"{MACHINE} 已注册为 {cards[0]}（未测试播放、录音或耳机）"
    if board.is_dir():
        if not linked(board / "driver", bus / "platform/drivers" / MACHINE):
            return "已创建声卡平台设备，未确认机器驱动绑定；检查模块和延迟探测"
        return "机器驱动已绑定，未找到所属 ALSA 声卡"
    acpi = bus / "acpi/devices"
    codecs = list(acpi.glob("10EC5659:*"))
    live = [node for node in codecs if read(node / "status") != "0"]
    if len(live) != 1:
        return "未确认唯一可见的 RT5659，先检查 ACPI 枚举"
    node = live[0]
    if (read(node / "hid"), read(node / "uid"), read(node / "path"), read(node / "status")) != (
            "10EC5659", "2", r"\_SB_.PCI0.I2C2.RTK3", "15"):
        return "RT5659 不符合已知 Windows 模式 RTK3 描述，跳过判断"
    client = bus / "i2c/devices" / ("i2c-" + node.name)
    if not linked(client / "firmware_node", node):
        return "找到 RTK3，但未确认对应的 I²C 设备"
    if not linked(client / "driver", bus / "i2c/drivers/rt5659"):
        return "RTK3 已枚举，未确认 rt5659 编解码器驱动绑定"
    dsp = [d for d in acpi.glob("808622A8:*") if read(d / "status") == "15"]
    if (len(dsp) != 1 or read(dsp[0] / "path") != r"\_SB_.PCI0.LPEA"
            or read(dsp[0] / "uid") != "1"):
        return "rt5659 已绑定，未确认唯一的 808622A8 音频控制器"
    return ("编解码器已绑定但没有 cht-bsw-rt5659 平台设备；检查 SST 与声卡匹配。"
            "原版 7.4 缺此匹配，仅装 UCM 不够，见 audio/README.md")


# linux_latte fix_file/tests/mipad2-ucm-dual-kernel-validation.json
UCM_PAIR = {
    "cht-bsw-rt5659.conf": "9b462faa50a7bebb04409fe4003208574824383e60ed69695d0af88e3e3c420d",
    "HiFi.conf": "115f9b103c42cff6ecbb67b9ae0a32cc1139d77bf44a3b9ccb727903739e6a22",
}


def ucm(root):
    # Reuse the offline manifest, not support.py's download entry point.
    data = runpy.run_path(str(BASE / "support.py"))
    profiles = [(Path(src).name, digest) for src, directory, digest in data["FILES"]
                if directory == str(UCM) + "/"]
    if len(profiles) != 4:
        return "未确认项目清单"
    found = {}
    for name, _ in profiles:
        path = root / UCM / name
        try:
            if path.is_file():
                with path.open("rb") as f:
                    content = f.read(65537)
                if len(content) <= 65536:
                    found[name] = hashlib.sha256(content).hexdigest()
        except OSError:
            pass
    if all(found.get(name) == digest for name, digest in UCM_PAIR.items()):
        extra = [name for name, _ in profiles if name not in UCM_PAIR
                 and os.path.lexists(root / UCM / name)]
        if extra:
            return "双文件版与额外功放文件并存，请核对来源，不覆盖"
        return "匹配项目双文件版（不需补四文件版的功放配置，未检查会话加载）"
    bad = [name for name, digest in profiles if found.get(name) != digest]
    if bad:
        return "项目目录下缺失、不可读或版本不同：" + "、".join(bad) + "（不覆盖）"
    return "4 个文件匹配项目版本（未检查当前会话是否加载）"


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
    touch = root / "sys/bus/i2c/devices/i2c-FTSC1000"
    if (read(touch / "waiting_for_supplier") == "1" and
            not (touch / "driver").is_symlink()):
        print("触屏：FTSC1000 已注册，正在等待依赖设备；不要重复添加外置模块。")
        if release in ("7.4.0-mipad2-ml1", "7.4.0-mipad2-ml2", "7.4.0-mipad2-map1",
                       "7.4.0-mipad2-aud1", "7.4.0-mipad2-tg1"):
            print("  持续等待时先核对 GPO1 复位控制器；参见 touchguard/README.md。")
    else:
        inspect("触屏", "touch/check.sh")
    inspect("屏幕背光", "backlight/check.sh")
    if release in ("7.4.0", "7.4.0-mipad2-ml1", "7.4.0-mipad2-ml2", "7.4.0-mipad2-map1",
                   "7.4.0-mipad2-aud1", "7.4.0-mipad2-tg2", "7.3.11-arch1-2"):
        inspect("下边框三键", "navkeys/navkeys.sh", "check")
    else:
        print("下边框三键：当前版本不适用此规则")
    if release.startswith("7.4") and "mipad2" not in release:
        inspect("自动旋转", "sensors/accel.sh", "check")
    else:
        print("自动旋转：跳过原版 7.4 专用的方向规则")
    inspect("蓝牙", "bluetooth/check.sh")
    print("Wi-Fi：" + wifi(root))
    radio_files(root, release)
    print("电池：" + battery(root, release))
    print("板载音频：" + audio(root))
    print("  Intel SST：intel/fw_sst_22a8.bin：" + firmware(root, release, "fw_sst_22a8.bin", "intel"))
    print("  ALSA UCM：" + ucm(root))
    print("上述固件仅检查磁盘上的文件，不代表本次启动实际加载的内容。")


if __name__ == "__main__":
    if len(sys.argv) != 1 or not os.geteuid():
        sys.exit("请用普通用户运行 python3 -IB kernel/mainline/quick/check.py")
    main(Path("/"), os.uname().machine, os.uname().release)
