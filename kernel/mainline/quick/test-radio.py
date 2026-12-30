#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline tests. Use a synthetic pair, never open a network connection."""
import hashlib
import importlib.util
import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("radio", Path(__file__).with_name("radio.py"))
radio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(radio)


class Pair(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.dest = self.base / "review"
        self.local = self.base / "fix file"
        self.local.mkdir()
        self.files = {n: bytes([i]) * length for i, (n, length) in enumerate(radio.SIZES.items())}
        self.hashes = {n: hashlib.sha256(data).hexdigest() for n, data in self.files.items()}
        for name, data in self.files.items():
            (self.local / name).write_bytes(data)
        self.net = self.enterContext(patch.object(radio, "urlopen", side_effect=AssertionError("network")))

    def stage(self, src):
        with patch.object(radio, "pins", return_value=self.hashes):
            radio.prepare(self.dest, src)

    def test_pinned_pair(self):
        self.assertEqual(set(radio.pins()), set(self.files))
        self.assertEqual(len(self.files), 2)
        with self.assertRaises(ValueError):
            radio.prepare(self.dest, self.local)
        self.assertFalse(self.dest.exists())

    def test_local(self):
        (self.local / "extra").write_bytes(b"not requested")
        self.stage(self.local)
        self.net.assert_not_called()
        actual = {p.relative_to(self.dest).as_posix() for p in self.dest.rglob("*") if p.is_file()}
        self.assertEqual(actual, {"SHA256SUMS", *(radio.BRCM + n for n in self.files)})
        subprocess.run(["sha256sum", "--quiet", "-c", "SHA256SUMS"], cwd=self.dest, check=True)
        with self.assertRaises(ValueError):
            self.stage(None)
        self.net.assert_not_called()

    def test_bad_inputs(self):
        name = self.local / "BCM4356A2.hcd"
        for body in (b"", b"X" * 64031, b"X" * 64032):
            name.write_bytes(body)
            with self.assertRaises(ValueError):
                self.stage(self.local)
            self.assertFalse(self.dest.exists())
        name.unlink()
        with self.assertRaises(FileNotFoundError):
            self.stage(self.local)
        name.symlink_to(self.local / "missing")
        with self.assertRaises(ValueError):
            self.stage(self.local)
        self.assertFalse(self.dest.exists())
        self.dest.symlink_to(self.base / "missing")
        with self.assertRaises(ValueError):
            self.stage(None)
        self.net.assert_not_called()

    def test_download(self):
        def fetch(url, timeout):
            self.assertEqual(timeout, 45)
            prefix = f"https://raw.githubusercontent.com/E7G/linux_latte/{radio.REV}/fix_file/"
            for n, data in self.files.items():
                if url == prefix + n.replace(" ", "%20"):
                    return io.BytesIO(data)
            self.fail(url)
        self.net.side_effect = fetch
        self.stage(None)
        self.assertEqual(self.net.call_count, 2)
        for n, data in self.files.items():
            self.assertEqual((self.dest / radio.BRCM / n).read_bytes(), data)

    def test_partial_download(self):
        self.net.side_effect = [io.BytesIO(next(iter(self.files.values()))), TimeoutError()]
        with self.assertRaises(TimeoutError):
            self.stage(None)
        self.assertFalse(self.dest.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
