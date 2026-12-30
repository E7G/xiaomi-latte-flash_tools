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
        for version, rules in (("7.4.0", [("sensors", "check")]), ("7.3.11-arch1-2", [("navkeys", "check")]),
                               ("7.4.0-mipad2-map1", [("navkeys", "check")]),
                               ("7.2.15-mipad2-integrated-lpat31", [])):
            calls, log = self.run_report(version)
            self.assertEqual(calls, [("touch",), ("backlight",), *rules, ("bluetooth",)])
            self.assertIn("不必重编内核", log)
            self.assertIn("backlight/README.md", log)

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

    def status(self):
        return quick.firmware(self.root, "7.4.0", quick.NVRAM)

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
