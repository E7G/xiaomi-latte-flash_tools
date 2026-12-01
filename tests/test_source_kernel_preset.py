#!/usr/bin/env python3
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / "scripts"))
from migrate_mipad2_source_preset import BASE, PRESET, RECEIPT, TEMPLATE, migrate

R32 = "7.2.15-mipad2-integrated-r32"
R33 = "7.2.15-mipad2-integrated-r33"


class SourceKernelPresetTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.preset = self.root / PRESET
        self.preset.parent.mkdir(parents=True)
        self.receipt = self.root / RECEIPT
        self.receipt.parent.mkdir(parents=True)
        self.stage_release(R32)
        self.template = TEMPLATE.read_bytes()

    def stage_release(self, release, *, base=BASE):
        directory = self.root / "usr/lib/modules" / release
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "vmlinuz").write_bytes(b"kernel fixture")
        (directory / "pkgbase").write_text(base + "\n")
        self.receipt.write_text(release + "\n")
        return directory

    def build_preset(self, base, release):
        build = (REPO / "build_rootfs.sh").read_text()
        fn = re.search(r"(?ms)^install_kernel_preset\(\) \{\n.*?^\}\n", build)
        self.assertIsNotNone(fn)
        script = fn[0] + "\ninstall_kernel_preset\n"
        return subprocess.run(["bash", "-eu", "-c", script], capture_output=True, text=True,
                              env={**os.environ, "mount_dir": str(self.root),
                                   "device_file": str(REPO / "device_files"),
                                   "KERNEL_PKGBASE": base, "kernel_release": release})

    def resolve(self, contents):
        # Only rebase the test's data paths. Run the actual Bash expression.
        preset = self.root / "source-fixture.preset"
        preset.write_bytes(contents.replace(b"/usr/share/doc/", os.fsencode(self.root) + b"/usr/share/doc/")
                           .replace(b"/usr/lib/modules/", os.fsencode(self.root) + b"/usr/lib/modules/"))
        return subprocess.check_output(["bash", "-eu", "-c",
                                        '. "$1"; printf "%s\n" "$ALL_kver" "${PRESETS[*]}" "$fallback_options"',
                                        "_", str(preset)], text=True).splitlines()

    def stock(self, *, fallback=b"-S autodetect"):
        return (b'ALL_config="/etc/mkinitcpio.conf"\n'
                b'ALL_kver="/usr/lib/modules/' + R32.encode() + b'/vmlinuz"\n'
                b"PRESETS=('default' 'fallback')\n"
                b'default_image="/boot/initramfs-linux-latte-integrated-7-2.img"\n'
                b'fallback_image="/boot/initramfs-linux-latte-integrated-7-2-fallback.img"\n'
                b'fallback_options="' + fallback + b'"\n')

    def test_new_source_image_tracks_package_without_rewriting_preset(self):
        result = self.build_preset(BASE, R32)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.preset.read_bytes(), self.template)
        self.assertEqual(self.resolve(self.template), [R32, "default fallback", "-S autodetect"])
        older = self.root / "usr/lib/modules" / R32
        (older / "vmlinuz").unlink()
        self.stage_release(R33)
        self.assertEqual(self.resolve(self.preset.read_bytes()),
                         [R33, "default fallback", "-S autodetect"])

    def test_builder_rejects_mismatched_receipt_but_preserves_other_packages(self):
        result = self.build_preset(BASE, R33)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.preset.exists())
        for base, release in (("linux-latte-cachyos", "6.14.0-mipad2-cachyos"),
                              (BASE + "-lpat31", "7.2.15-mipad2-integrated-lpat31")):
            result = self.build_preset(base, release)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(f'ALL_kver="/usr/lib/modules/{release}/vmlinuz"',
                          (self.preset.parent / (base + ".preset")).read_text())
        self.receipt.unlink()
        self.assertEqual(self.build_preset(BASE, "7.2.0-mipad2-integrated-r4").returncode, 0)
        self.assertIn('ALL_kver="/usr/lib/modules/7.2.0-mipad2-integrated-r4/vmlinuz"',
                      self.preset.read_text())

    def test_bad_missing_or_mismatched_receipt_fails_without_host_kernel_fallback(self):
        invalid = "invalid-mipad2-source-kernel"
        for value in ("", R32 + "\n" + R33, "6.14.0-mipad2-cachyos",
                      "7.2.15-mipad2-integrated-r032", "../../boot/vmlinuz"):
            with self.subTest(value=value):
                self.receipt.write_text(value + "\n")
                self.assertEqual(self.resolve(self.template)[0], invalid)
        self.receipt.unlink()
        self.assertEqual(self.resolve(self.template)[0], invalid)
        directory = self.stage_release(R32, base="other")
        self.assertEqual(self.resolve(self.template)[0], invalid)
        (directory / "vmlinuz").unlink()
        self.assertEqual(self.resolve(self.template)[0], invalid)

    def test_apply_and_dry_run_preserve_options_mode_and_other_presets(self):
        previous = self.stock(fallback=b"-S autodetect -v") + b"# local change\n"
        self.preset.write_bytes(previous)
        self.preset.chmod(0o640)
        other = self.preset.parent / "linux-latte-integrated-7-2-lpat31.preset"
        other.write_bytes(previous)
        self.assertIn("can be migrated", migrate(self.root, check_only=True))
        self.assertEqual(self.preset.read_bytes(), previous)
        self.assertIn("migrated stock", migrate(self.root))
        self.assertEqual(self.preset.stat().st_mode & 0o777, 0o640)
        self.assertEqual(self.preset.stat().st_uid, os.geteuid())
        self.assertEqual(self.preset.read_bytes().split(b"# END MIPAD2 SOURCE KERNEL RELEASE\n", 1)[1],
                         previous.split(b"\n", 2)[2])
        self.assertEqual(self.resolve(self.preset.read_bytes()),
                         [R32, "default fallback", "-S autodetect -v"])
        self.assertEqual(other.read_bytes(), previous)
        self.assertEqual(migrate(self.root), "already migrated")

    def test_preserve_custom_stale_linked_or_conflicting_inputs(self):
        stock = self.stock()
        for custom in (
                stock.replace(b"/usr/lib/modules/", b"/srv/kernel/"),
                stock.replace(R32.encode(), R33.encode()),
                stock + b'ALL_kver="/boot/custom"\n',
                b"# custom entry\n" + stock):
            with self.subTest(preset=custom):
                self.preset.write_bytes(custom)
                with self.assertRaises(ValueError):
                    migrate(self.root)
                self.assertEqual(self.preset.read_bytes(), custom)
        self.preset.write_bytes(stock)
        link = self.preset.parent / "hardlink.preset"
        os.link(self.preset, link)
        with self.assertRaises(ValueError):
            migrate(self.root)
        self.preset.unlink()
        self.preset.symlink_to(link)
        with self.assertRaises(ValueError):
            migrate(self.root)
        self.assertEqual(link.read_bytes(), stock)

    def test_failed_replacement_keeps_original_and_removes_temp_file(self):
        stock = self.stock()
        self.preset.write_bytes(stock)
        with patch("migrate_mipad2_source_preset.os.replace", side_effect=OSError("fixture failure")):
            with self.assertRaises(OSError):
                migrate(self.root)
        self.assertEqual(self.preset.read_bytes(), stock)
        self.assertEqual(list(self.preset.parent.iterdir()), [self.preset])


if __name__ == "__main__":
    unittest.main()
