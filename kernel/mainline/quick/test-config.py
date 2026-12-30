#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import contextlib
import gzip
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("config", Path(__file__).with_name("config.py"))
cfg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cfg)
ARCH = "7.3.11-arch1-2"
MODULES = ["mmc_core", "mmc_block", "sdhci", "sdhci-acpi", "rpmb-core"]


class Candidate(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / ".config"
        self.header = ("#\n# Automatically generated file; DO NOT EDIT.\n"
                       "# Linux/x86 7.3.11-arch1 Kernel Configuration\n#\n")
        self.values = dict.fromkeys((*cfg.CORE, *cfg.ROOT, "MODULES"), "y")
        self.values["CC_VERSION_TEXT"] = '"gcc"'

    def write(self):
        self.path.write_text(self.header + "".join(f"CONFIG_{k}={v}\n" for k, v in self.values.items())
                             + "# end of Kernel hacking\n")

    def audit(self, *args):
        self.write()
        with contextlib.redirect_stdout(io.StringIO()):
            return cfg.audit([str(self.path), *args])

    def test_core(self):
        self.assertEqual(self.audit(), 0)
        for key in (*cfg.CORE, *cfg.ROOT):
            with patch.dict(self.values, {key: "n"}):
                if key == "X86_64":
                    with self.assertRaises(ValueError):
                        self.audit()
                else:
                    self.assertEqual(self.audit(), 1)

    def test_early_drivers(self):
        for key, name in cfg.ROOT.items():
            with patch.dict(self.values, {key: "m"}):
                self.assertEqual(cfg.early_modules(self.values), [name])
                self.assertEqual(self.audit(), 1)
        self.values["RPMB"] = "m"
        with self.assertRaises(ValueError):
            self.audit()
        for key in ("MMC", "MMC_BLOCK", "MMC_SDHCI", "MMC_SDHCI_ACPI"):
            self.values[key] = "m"
        self.assertEqual(cfg.early_modules(self.values), MODULES)
        with self.assertRaises(ValueError):
            self.audit("7.3.11-arch10", "wrong.img")
        with patch.object(cfg, "inspect_image", return_value=[]) as inspect:
            self.assertEqual(self.audit(ARCH, "ok.img"), 0)
            inspect.assert_called_once_with(Path("ok.img"), ARCH, MODULES)

    def test_archives(self):
        base = f"./usr/lib/modules/{ARCH}/kernel/"
        files = ["./init"] + [base + m + ".ko.zst" for m in MODULES]
        self.assertEqual(cfg.check_paths(files, ARCH, MODULES), [])
        self.assertEqual(cfg.check_paths(files, ARCH + "0", MODULES), MODULES)
        self.assertEqual(cfg.check_paths(files[:-1], ARCH, MODULES), ["rpmb-core"])
        for ext in ("", ".gz", ".xz", ".zst"):
            alias = f"lib/modules/{ARCH}/rpmb_core.ko" + ext
            self.assertEqual(cfg.check_paths(files[:-1] + [alias], ARCH, MODULES), [])
            self.assertEqual(cfg.check_paths(files + [alias], ARCH, MODULES), ["rpmb-core"])
        for bad in ("../", "./", "/", "firmware/../../"):
            self.assertEqual(cfg.check_paths(files[:-1] + [base + bad + "rpmb-core.ko"], ARCH,
                                             MODULES), ["rpmb-core"])
        for bad in (files[1:], files + ["init"]):
            with self.assertRaises(ValueError):
                cfg.check_paths(bad, ARCH, MODULES)

    def test_input(self):
        self.write()
        data = self.path.read_bytes()
        self.path.write_bytes(gzip.compress(data))
        self.assertEqual(cfg.config(self.path), ("7.3.11-arch1", self.values))
        for bad in (b"CONFIG_MMC=y", data.split(b"# end of Kernel hacking")[0], data + b"CONFIG_MMC=m\n", data + b"# CONFIG_MMC is not set\n",
                    data.replace(b"x86 ", b"arm64 "), data.replace(b"7.3.11-arch1", b"6.14.0"),
                    gzip.compress(b"z" * 2100000), data + b"\0"):
            self.path.write_bytes(bad)
            with self.assertRaises(ValueError):
                cfg.config(self.path)


if __name__ == "__main__":
    unittest.main(verbosity=2)
