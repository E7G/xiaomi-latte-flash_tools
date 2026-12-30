#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Fixtures for the read-only overview. Never use host /sys or run a real install."""
import contextlib
import gzip
import hashlib
import importlib.util
import io
import lzma
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

here = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("quick", here / "check.py")
quick = importlib.util.module_from_spec(spec)
spec.loader.exec_module(quick)


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data if isinstance(data, bytes) else data.encode())
    return path


class Overview(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.dmi = self.root / "sys/class/dmi/id"
        put(self.dmi / "sys_vendor", "Xiaomi Inc\n")
        put(self.dmi / "product_name", "Mipad2\n")
        self.fw = self.root / "lib/firmware"
        self.name = "brcm/" + quick.NVRAM
        self.config = self.root / "proc/config.gz"
        self.override = self.root / "sys/module/firmware_class/parameters/path"
        self.pci = self.root / "sys/bus/pci/devices"
        self.card = self.pci / "0000:01:00.0"
        put(self.card / "vendor", "0x14e4")
        put(self.card / "device", "0x43ec")
        self.pins = patch.dict(quick.PINS)
        self.pins.start()
        self.addCleanup(self.pins.stop)

    def run_report(self, version):
        output = io.StringIO()
        calls = []

        def fake(cmd, **kwargs):
            calls.append(tuple(map(str, cmd[1:])))
            return subprocess.CompletedProcess(cmd, 2, 'CANDIDATE: fixture', '')

        with patch.object(quick.subprocess, "run", fake), contextlib.redirect_stdout(output):
            quick.main(self.root, "x86_64", version)
        return [(Path(p).parent.name, *args) for p, *args in calls], output.getvalue()

    def test_gates(self):
        for version in ("6.14", "7.40", "7.3.11-arch1-20", "7.4/other"):
            with self.assertRaises(SystemExit):
                self.run_report(version)
        put(self.dmi / "product_name", "Mipad20")
        with self.assertRaises(SystemExit):
            self.run_report("7.4.0")

    def test_commands(self):
        for version, rules in (("7.4.0", [("navkeys", "check"), ("sensors", "check")]),
                               ("7.4.0-test", [("sensors", "check")]),
                               ("7.4.0-mipad2-aud1", [("navkeys", "check")]),
                               ("7.4.0-mipad2-tg2", [("navkeys", "check")]),
                               ("7.3.11-arch1-2", [("navkeys", "check")]),
                               ("7.4.0-mipad2-map1", [("navkeys", "check")]),
                               ("7.2.15-mipad2-integrated-lpat31", [])):
            calls, log = self.run_report(version)
            self.assertEqual(calls, [("touch",), ("backlight",), *rules, ("bluetooth",)])
            self.assertIn("不必重编内核", log)
            self.assertIn("backlight/README.md", log)

    def test_waiting_touch(self):
        touch = self.root / "sys/bus/i2c/devices/i2c-FTSC1000"
        put(touch / "waiting_for_supplier", "1\n")
        for ver in ("7.4.0-mipad2-aud1", "7.4.0", "7.4.0-mipad2-tg2"):
            calls, log = self.run_report(ver)
            self.assertNotIn(("touch",), calls)
            self.assertIn("等待依赖设备", log)
            self.assertNotIn("不必重编内核", log)
            self.assertEqual("touchguard/README.md" in log, ver.endswith("-aud1"))
        (touch / "driver").symlink_to(self.root / "drivers/i2c_hid")
        self.assertIn(("touch",), self.run_report("7.4.0")[0])
        (touch / "driver").unlink()
        put(touch / "waiting_for_supplier", "0\n")
        self.assertIn(("touch",), self.run_report("7.4.0")[0])

    def test_pins(self):
        files = runpy.run_path(str(here.parent / "support.py"))["FILES"]
        self.assertEqual(quick.PINS, {n: h for n, d, h in files if "brcm/" in d})

    def test_interface(self):
        self.assertIn("未绑定", quick.wifi(self.root))
        (self.card / "driver").symlink_to(self.root / "drivers/brcmfmac")
        (self.root / "sys/class/net/wlan0/wireless").mkdir(parents=True)
        self.assertIn("未找到无线接口", quick.wifi(self.root))
        (self.card / "net/wlp1s0/wireless").mkdir(parents=True)
        self.assertIn("已注册", quick.wifi(self.root))
        put(self.pci / "other/vendor", "0x14e4")
        put(self.pci / "other/device", "0x43ec")
        self.assertIn("唯一", quick.wifi(self.root))

    def test_gauge_enumeration(self):
        bus = self.root / "sys/bus"
        node = bus / "acpi/devices/TXN27520:03"
        client = bus / "i2c/devices/i2c-TXN27520:03"
        put(node / "hid", "TXN27520")
        put(node / "path", r"\_SB_.PCI0.I2C1.ANF1")
        put(node / "status", "0")
        self.assertIn("隐藏", quick.battery(self.root, "7.4.0"))
        put(node / "status", "15")
        client.mkdir(parents=True)
        self.assertNotIn("0x55", quick.battery(self.root, "7.4.0"))
        (client / "firmware_node").symlink_to(node)
        for release in ("7.4.0", "7.3.11-arch1-2"):
            self.assertIn("0x55", quick.battery(self.root, release))
        for release in ("7.4.0-mipad2-aud1", "7.2.15-mipad2-integrated-lpat31"):
            self.assertNotIn("0x55", quick.battery(self.root, release))
        (client / "driver").symlink_to(bus / "i2c/drivers/test")
        self.assertNotIn("0x55", quick.battery(self.root, "7.4.0"))
        (client / "driver").unlink()
        put(node / "path", r"\_SB_.PCI0.I2C1.ANF2")
        self.assertNotIn("0x55", quick.battery(self.root, "7.4.0"))
        (client.parent / "i2c-bq27520").mkdir()
        self.assertIn("多个", quick.battery(self.root, "7.4.0"))
        (client / "firmware_node").unlink()
        client.rmdir()
        self.assertIn("已有板级", quick.battery(self.root, "7.4.0"))

    def test_battery(self):
        supplies = self.root / "sys/class/power_supply"
        bus = self.root / "sys/bus/i2c"
        driver = bus / "drivers/bq27xxx-battery"
        driver.mkdir(parents=True)
        self.assertIn("板级枚举", quick.battery(self.root))
        client = bus / "devices/i2c-TXN27520:01"
        client.mkdir(parents=True)
        self.assertIn("不要重复", quick.battery(self.root))
        gauge = supplies / "bq27520-3"
        put(gauge / "type", "Battery")
        (gauge / "device").symlink_to(client)
        self.assertIn("绑定", quick.battery(self.root))
        (client / "driver").symlink_to(driver)
        self.assertIn("快照", quick.battery(self.root))
        put(gauge / "status", "Full")
        put(gauge / "capacity", "100")
        put(gauge / "current_now", "-836000")
        self.assertIn("状态未知", quick.battery(self.root))
        charger = supplies / "bq25890-charger-1"
        online = put(charger / "online", "0")
        put(charger / "type", "USB")
        put(charger / "model_name", "BQ25890")
        self.assertIn("状态未知", quick.battery(self.root))
        path = bus / "drivers/bq25890-charger"
        path.mkdir()
        device = bus / "devices/i2c-bq25890"
        device.mkdir()
        (charger / "device").symlink_to(device)
        (device / "driver").symlink_to(path)
        report = quick.battery(self.root)
        for word in ("100%", "-836 mA", "离线", "gauge/README.md"):
            self.assertIn(word, report)
        put(online, "1")
        self.assertIn("在线", quick.battery(self.root))
        put(gauge / "current_now", "0")
        self.assertNotIn("gauge/", quick.battery(self.root))
        put(gauge / "current_now", "-836000")
        put(gauge / "status", "Discharging")
        self.assertNotIn("gauge/", quick.battery(self.root))
        put(gauge / "capacity", "101")
        self.assertIn("快照", quick.battery(self.root))
        put(gauge / "capacity", "100")
        original = quick.read
        sample = iter(["1", "0"])
        with patch.object(quick, "read", lambda p: next(sample) if p == online else original(p)):
            self.assertIn("变化", quick.battery(self.root))
        put(supplies / "bq27520-4/type", "Battery")
        self.assertIn("不明确", quick.battery(self.root))

    def test_power_direction_and_input(self):
        supplies = self.root / "sys/class/power_supply"
        gauge = supplies / "bq27520-0"
        charger = supplies / "bq25890-charger-0"
        for node, driver in ((gauge, "bq27xxx-battery"), (charger, "bq25890-charger")):
            path = self.root / "sys/bus/i2c/drivers" / driver
            path.mkdir(parents=True)
            (node / "device").mkdir(parents=True)
            (node / "device/driver").symlink_to(path)
        put(gauge / "type", "Battery")
        put(gauge / "capacity", "11")
        put(gauge / "status", "Charging")
        current = put(gauge / "current_now", "1775000")
        put(charger / "type", "USB")
        model = put(charger / "model_name", "BQ25890")
        online = put(charger / "online", "1")
        put(charger / "input_current_limit", "3250000")
        self.assertIn("USB 类型未知", quick.battery(self.root))
        usb = put(charger / "usb_type", "Unknown SDP [DCP] CDP")
        report = quick.battery(self.root)
        for word in ("11%", "净充电 1775 mA", "驱动报告 DCP"):
            self.assertIn(word, report)
        self.assertNotIn("3250", report)
        put(current, "-836000")
        put(gauge / "status", "Discharging")
        put(usb, "Unknown [SDP] DCP CDP")
        report = quick.battery(self.root)
        self.assertIn("净放电 -836 mA", report)
        self.assertIn("在线（驱动报告 SDP）", report)
        put(online, "0")
        self.assertNotIn("SDP", quick.battery(self.root))
        put(online, "1")
        put(model, "BQ25892")
        self.assertIn("状态未知", quick.battery(self.root))
        put(model, "BQ25890")
        original = quick.read
        for attr, values in ((usb, ["[SDP] DCP", "SDP [DCP]"]),
                             (current, ["-1000", "1000"]), (current, ["0", "-1000"]),
                             (current, ["-1000", ""])):
            samples = iter(values)
            with patch.object(quick, "read", lambda p: next(samples) if p == attr else original(p)):
                self.assertIn("稍后", quick.battery(self.root))
        put(supplies / "bq25890-charger-1/online", "1")
        self.assertIn("状态未知", quick.battery(self.root))

    def test_usb_type(self):
        self.assertEqual(quick.selected_usb_type("Unknown SDP DCP [CDP]"), "CDP")
        for bad in ("SDP DCP", "[Unknown] SDP DCP", "[DCP] [SDP]", "[DCP] DCP",
                    "x[DCP]", "[DCP] x", "[]", "DCP]", "[PD]", ""):
            self.assertEqual(quick.selected_usb_type(bad), "")

    def test_audio_enumeration(self):
        bus = self.root / "sys/bus"
        devices = bus / "acpi/devices"
        node = devices / "10EC5659:41"
        self.assertIn("ACPI 枚举", quick.audio(self.root))
        for name, value in (("status", "15"), ("hid", "10EC5659"), ("uid", "2"),
                            ("path", r"\_SB_.PCI0.I2C2.RTK3")):
            put(node / name, value)
        other = put(devices / "10EC5659:00/status", "15")
        self.assertIn("唯一", quick.audio(self.root))
        put(other, "0")
        put(node / "uid", "1")
        self.assertIn("跳过", quick.audio(self.root))
        put(node / "uid", "2")
        client = bus / "i2c/devices/i2c-10EC5659:41"
        client.mkdir(parents=True)
        companion = client / "firmware_node"
        companion.symlink_to(other.parent)
        self.assertIn("I²C", quick.audio(self.root))
        companion.unlink()
        companion.symlink_to(node)
        driver = bus / "i2c/drivers/rt5659"
        (client / "driver").symlink_to(driver)
        self.assertIn("编解码器驱动", quick.audio(self.root))
        driver.mkdir(parents=True)
        self.assertIn("控制器", quick.audio(self.root))
        dsp = devices / "808622A8:00"
        put(dsp / "status", "15")
        put(dsp / "path", r"\_SB_.PCI0.LPEA")
        put(dsp / "uid", "1")
        self.assertIn("仅装 UCM 不够", quick.audio(self.root))
        put(dsp / "status", "0")
        self.assertNotIn("仅装 UCM", quick.audio(self.root))

    def test_audio_card(self):
        platform = self.root / "sys/bus/platform"
        board = platform / "devices" / quick.MACHINE
        driver = platform / "drivers" / quick.MACHINE
        board.mkdir(parents=True)
        driver.mkdir(parents=True)
        self.assertIn("未确认机器驱动", quick.audio(self.root))
        (board / "driver").symlink_to(driver)
        sound = self.root / "sys/class/sound"
        hdmi = platform / "devices/hdmi"
        hdmi.mkdir()
        for card, dev in (("card0", hdmi), ("card3-other", board)):
            (sound / card).mkdir(parents=True)
            (sound / card / "device").symlink_to(dev)
        self.assertIn("未找到所属", quick.audio(self.root))
        (sound / "card3").mkdir()
        (sound / "card3/device").symlink_to(board)
        self.assertIn("已注册为 card3", quick.audio(self.root))
        (sound / "card4").mkdir()
        (sound / "card4/device").symlink_to(board)
        self.assertIn("不明确", quick.audio(self.root))

    def test_two_file_ucm(self):
        folder = self.root / quick.UCM
        pair = {n: hashlib.sha256(n.encode()).hexdigest() for n in quick.UCM_PAIR}
        with patch.dict(quick.UCM_PAIR, pair):
            for name in pair:
                put(folder / name, name)
            self.assertIn("匹配项目双文件版", quick.ucm(self.root))
            extra = folder / "FactoryAmplifiers.conf"
            extra.symlink_to(folder / "missing")
            self.assertIn("并存", quick.ucm(self.root))
            extra.unlink()
            put(folder / "HiFi.conf", "modified")
            self.assertNotIn("匹配项目双文件版", quick.ucm(self.root))
            self.assertIn("HiFi.conf", quick.ucm(self.root))

    def test_audio_files(self):
        name = "fw_sst_22a8.bin"
        put(self.fw / "brcm" / name, b"wrong")
        self.assertIn("未找到", quick.firmware(self.root, "7.4.0", name, "intel"))
        put(self.fw / "intel" / (name + ".xz"), b"fixture")
        put(self.config, gzip.compress(b"CONFIG_FW_LOADER_COMPRESS_XZ=y\n"))
        self.assertIn("未核验版本", quick.firmware(self.root, "7.4.0", name, "intel"))
        self.assertIn("HiFi.conf", quick.ucm(self.root))
        files = runpy.run_path(str(here.parent / "support.py"))["FILES"]
        pins = []
        for src, directory, digest in files:
            if Path(directory) != quick.UCM:
                continue
            put(self.root / directory / Path(src).name, src)
            pins.append((src, directory, hashlib.sha256(src.encode()).hexdigest()))
        self.assertEqual(len(pins), 4)
        with patch.object(quick.runpy, "run_path", return_value={"FILES": pins}):
            self.assertIn("4 个文件匹配", quick.ucm(self.root))
            put(self.root / quick.UCM / "HiFi.conf", b"modified")
            self.assertIn("HiFi.conf", quick.ucm(self.root))
            self.assertNotIn("FactoryAmplifiers.conf", quick.ucm(self.root))

    def status(self):
        return quick.firmware(self.root, "7.4.0", quick.NVRAM)

    def test_radio_filenames(self):
        generic = "brcm/brcmfmac4356-pcie"
        board = "brcm/brcmfmac4356-pcie.Xiaomi Inc-Mipad2.bin"
        report = lambda: self.run_report("7.4.0")[1]
        self.assertIn("未见 Wi-Fi 主固件", report())
        put(self.fw / (generic + ".txt"), b"cal")
        self.assertIn("通用 .txt", report())
        put(self.fw / (board + ".xz"), lzma.compress(b"blob"))
        self.assertIn(Path(board).name, report())
        self.assertNotIn("未见 Wi-Fi 主固件", report())
        put(self.fw / (generic + ".bin"), b"other")
        put(self.fw / self.name, b"cal")
        put(self.fw / "brcm" / quick.HCD, b"hcd")
        put(self.root / "sys/module/brcmfmac/parameters/alternative_fw_path", "override")
        log = report()
        self.assertIn("已指定其他目录", log)
        self.assertLess(log.index(Path(board).name), log.index("brcmfmac4356-pcie.bin"))
        self.assertNotIn("通用 .txt", log)
        self.assertNotIn("mipad2 radio", log)
        self.assertIn("不同，不覆盖", log)

    def test_arch_firmware_links(self):
        name = "brcmfmac4356-pcie.bin"
        link = self.fw / "brcm" / (name + ".zst")
        link.parent.mkdir(parents=True)
        link.symlink_to("../cypress/cyfmac4356-pcie.bin.zst")
        put(self.config, gzip.compress(b"CONFIG_FW_LOADER_COMPRESS_ZSTD=y\n"))
        self.assertIn("cypress", self.run_report("7.4.0")[1])
        payload = b"data" * 150000
        put(self.fw / "cypress/cyfmac4356-pcie.bin.zst",
            subprocess.check_output(["zstd", "-qc"], input=payload))
        with patch.dict(quick.ARCH_RADIO, {name: hashlib.sha256(payload).hexdigest()}):
            self.assertIn("匹配 Arch", quick.firmware(self.root, "7.4.0", name))
            board = "brcmfmac4356-pcie.Xiaomi Inc-Mipad2.bin"
            (link.parent / (board + ".zst")).symlink_to(link.readlink())
            self.assertIn("匹配 Arch", quick.firmware(self.root, "7.4.0", board))
            put(self.fw / "updates/brcm" / name, b"another distro")
            self.assertIn("不代表损坏", quick.firmware(self.root, "7.4.0", name))

    def test_priority(self):
        put(self.override, "/custom")
        quick.PINS[quick.NVRAM] = hashlib.sha256(b"match").hexdigest()
        put(self.root / "custom" / (self.name + ".xz"), lzma.compress(b"other"))
        put(self.fw / self.name, b"match")
        self.assertEqual(self.status(), "匹配项目版本")
        put(self.fw / "updates/7.4.0" / self.name, b"bad")
        self.assertIn("不同", self.status())
        put(self.root / "custom" / self.name, b"match")
        self.assertEqual(self.status(), "匹配项目版本")
        put(self.root / "custom" / self.name, b"")
        self.assertIn("空文件", self.status())

    def test_compression(self):
        quick.PINS[quick.NVRAM] = hashlib.sha256(b"match").hexdigest()
        put(self.fw / (self.name + ".xz"), lzma.compress(b"match"))
        self.assertIn("未确认", self.status())
        put(self.config, gzip.compress(b"CONFIG_FW_LOADER=y\n"))
        self.assertIn("未找到", self.status())
        put(self.config, gzip.compress(b"CONFIG_FW_LOADER_COMPRESS_XZ=y\nCONFIG_FW_LOADER_COMPRESS_ZSTD=y\n"))
        self.assertEqual(self.status(), "匹配项目版本")
        zst = put(self.fw / (self.name + ".zst"), b"invalid")
        self.assertIn("解压失败", self.status())
        put(zst, subprocess.check_output(["zstd", "-qc"], input=b"match"))
        self.assertEqual(self.status(), "匹配项目版本")
        put(zst, subprocess.check_output(["zstd", "-qc"], input=b"A" * 70000))
        self.assertIn("不同", self.status())


if __name__ == "__main__":
    unittest.main(verbosity=2)
