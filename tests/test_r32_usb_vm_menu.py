#!/usr/bin/env python3
"""No-host-disk tests for the disposable USB boot-menu instrumentation."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from instrument_r32_usb_menu import instrument, boot_ok
from select_mipad2_preview_vm import resolve

DEFAULT = (
    "menuentry 'Arch Linux' {\n"
    "\tlinux /vmlinuz-linux-latte-integrated-7-2 "
    "root=UUID=6c0a601a-f31f-402f-9238-53f9302533f0 rw rootflags=subvol=@ loglevel=3 quiet splash\n"
    "\tinitrd /initramfs-linux-latte-integrated-7-2.img\n"
    "}\n"
)


class UsbMenuTest(unittest.TestCase):
    def test_adds_only_the_diagnostic_menu_instrumentation(self):
        text = instrument(DEFAULT)
        self.assertIn("root=UUID=6c0a601a-f31f-402f-9238-53f9302533f0 rw rootflags=subvol=@", text)
        self.assertIn("\tinitrd /initramfs-linux-latte-integrated-7-2.img\n", text)
        self.assertIn("console=ttyS0,115200", text)
        self.assertIn("systemd.mask=mipad2-usb-installer.service", text)
        self.assertIn("echo R32_USB_GRUB_ENTERED=1", text)
        self.assertNotIn("quiet", text)
        self.assertNotIn("loglevel=3", text)

    def test_requires_expected_root_and_kernel(self):
        for old, new in (
            ("root=UUID=", "root=PARTUUID="),
            ("rootflags=subvol=@", "rootflags=subvol=@home"),
            ("vmlinuz-linux-latte-integrated-7-2", "vmlinuz-linux"),
            ("quiet splash", "quiet; reboot"),
        ):
            with self.assertRaises(ValueError, msg=old):
                instrument(DEFAULT.replace(old, new))

    def test_handles_the_fallback_initrd_without_replacing_it(self):
        extra = DEFAULT.replace("/initramfs-linux-latte-integrated-7-2.img",
                                "/initramfs-linux-latte-integrated-7-2-fallback.img")
        text = instrument(DEFAULT + extra)
        self.assertEqual(text.count("echo R32_USB_GRUB_ENTERED=1"), 2)
        self.assertIn("/initramfs-linux-latte-integrated-7-2-fallback.img", text)


    def test_r33_instrumentation_keeps_installer_masked_and_original_paths(self):
        text = instrument(DEFAULT, "r33")
        self.assertIn("R33_USB_GRUB_ENTERED=1", text)
        self.assertNotIn("R32_USB_GRUB_ENTERED", text)
        self.assertIn("rootflags=subvol=@ ", text)
        self.assertIn("systemd.mask=mipad2-usb-installer.service", text)
        with self.assertRaises(ValueError):
            instrument(DEFAULT, "r33; reboot")

    def test_r34_requires_its_own_boot_marker_and_release(self):
        self.assertIn("echo R34_USB_GRUB_ENTERED=1", instrument(DEFAULT, "r34"))
        log = ("R34_USB_GRUB_ENTERED=1\nLinux version 7.2.15-mipad2-integrated-r34 \n"
               "Kernel command line: systemd.mask=mipad2-usb-installer.service\nmipad2 login:")
        self.assertTrue(boot_ok(log, "r34"))
        self.assertFalse(boot_ok(log, "r33"))
        self.assertFalse(boot_ok(log.replace("r34 ", "r33 "), "r34"))

    def test_r36_requires_its_own_boot_marker_and_release(self):
        self.assertIn("echo R36_USB_GRUB_ENTERED=1", instrument(DEFAULT, "r36"))
        log = ("R36_USB_GRUB_ENTERED=1\nLinux version 7.2.15-mipad2-integrated-r36 \n"
               "Kernel command line: systemd.mask=mipad2-usb-installer.service\nmipad2 login:")
        self.assertTrue(boot_ok(log, "r36"))
        self.assertFalse(boot_ok(log, "r34"))
        self.assertFalse(boot_ok(log.replace("r36 ", "r34 "), "r36"))

    def test_console_gate_requires_correct_release_and_masked_installer(self):
        log = ("R33_USB_GRUB_ENTERED=1\r\n"
               "[    0.0] Linux version 7.2.15-mipad2-integrated-r33 \n"
               "[    0.0] Kernel command line: quiet systemd.mask=mipad2-usb-installer.service\n"
               "\x1b[10m mipad2 login:\r\n")
        self.assertTrue(boot_ok(log, "r33"))
        self.assertFalse(boot_ok(log, "r32"))
        for invalid in (log.replace("r33 ", "r330 "),
                        log.replace("systemd.mask=", "nosystemd.mask="),
                        log.replace("mipad2 login:", "emergency mode"),
                        log.replace("R33_USB_GRUB_ENTERED", "R32_USB_GRUB_ENTERED")):
            self.assertFalse(boot_ok(invalid, "r33"), invalid)


ROOT = Path(__file__).resolve().parents[1]
PRODUCER = "cfc1a907a384add40b887c18f8a53bdc114b5ee4"
RUN = "46757491959"
DIGEST = "a" * 64


class ExactProducerTest(unittest.TestCase):
    def test_r32_legacy_defaults_and_complete_explicit_pins(self):
        package = resolve("package", "r32")
        self.assertEqual(package["run"], "46117291288")
        self.assertEqual(package["retained"], "true")
        self.assertEqual(resolve("usb", "r32")["artifact"], "mipad2-7215-usb-preview-not-for-production")
        for kind in ("usb", "package"):
            explicit = resolve(kind, "r32", RUN, PRODUCER, DIGEST)
            self.assertEqual(explicit["retained"], "false")
            self.assertEqual(explicit["run"], RUN)
            self.assertEqual(explicit["sha256"], DIGEST)
            self.assertEqual(explicit["release"], "7.2.15-mipad2-integrated-r32")
            for fields in (("", PRODUCER, DIGEST), (RUN, "", DIGEST), (RUN, PRODUCER, "")):
                with self.subTest(kind=kind, fields=fields), self.assertRaises(ValueError):
                    resolve(kind, "r32", *fields)

    def test_r33_requires_all_pins_and_names_usb_artifact_separately(self):
        package = resolve("package", "r33", RUN, PRODUCER, DIGEST)
        usb = resolve("usb", "r33", RUN, PRODUCER, DIGEST)
        self.assertEqual(package["artifact"], "xiaomi-latte-cachyos-kernel")
        self.assertEqual(package["release"], "7.2.15-mipad2-integrated-r33")
        self.assertEqual(usb["source"], "d7734a959ba853ddec3e05ec93af04c2383c9a87")
        self.assertEqual(usb["artifact"], "mipad2-7215-usb-preview-not-for-production-r33")
        for run, sha, digest in (("", PRODUCER, DIGEST), (RUN, "", DIGEST),
                                 (RUN, PRODUCER, ""), ("01", PRODUCER, DIGEST),
                                 (RUN, PRODUCER, DIGEST[:63])):
            with self.subTest(run=run, sha=sha, digest=digest), self.assertRaises(ValueError):
                resolve("package", "r33", run, sha, digest)

    def test_r34_has_isolated_paths_and_rejects_absent_digest(self):
        usb = resolve("usb", "r34", RUN, PRODUCER, DIGEST)
        self.assertEqual(usb["release"], "7.2.15-mipad2-integrated-r34")
        self.assertEqual(usb["artifact"], "mipad2-7215-usb-preview-not-for-production-r34")
        self.assertEqual(usb["receipt"], "mipad2-7215-usb-rootfs-vm-receipt-r34")
        with self.assertRaises(ValueError):
            resolve("package", "r34", RUN, PRODUCER)

    @unittest.skipUnless(shutil.which("jq"), "real jq required for workflow-command test")
    def test_workflow_rejects_wrong_producer_or_wrong_published_step(self):
        mock_gh = r'''
gh() {
    case "$2" in
      */jobs) cat "$MOCK_JOBS" ;;
      */actions/runs/46757491959) cat "$MOCK_RUN" ;;
      *) return 1 ;;
    esac
}
export -f gh
bash scripts/resolve_mipad2_preview_vm.sh "$1"
'''
        for profile in ("r33", "r34", "r36"):
            self.check_producer_profile(mock_gh, profile)
        self.check_producer_profile(mock_gh, "r32")

    def check_producer_profile(self, mock_gh, profile):
        for kind, job, step in (
            ("package", "kernel", "Upload kernel package for DNX job"),
            ("usb", "dnx", "Upload one-click USB installer image"),
        ):
            base = dict(head_sha=PRODUCER, event="workflow_dispatch", path=".github/workflows/build-dnx.yml",
                        display_title=f"Mi Pad 2 7.2.15 {profile} USB and DNX preview",
                        status="completed", conclusion="success")
            ok = dict(name=job, status="completed", conclusion="success",
                      steps=[dict(name=step, conclusion="success")])
            for meta, jobs, expect in (
                    (base, [ok], True),
                    (dict(base, status="in_progress", conclusion=None), [ok], kind == "package"),
                    (dict(base, head_sha="b" * 40), [ok], False),
                    (dict(base, display_title=base["display_title"].replace(
                        profile, "r34" if profile == "r32" else "r32")), [ok], False),
                    (dict(base, display_title="Mi Pad 2 7.2.15 qualified-source USB and DNX preview"),
                     [ok], False),
                    (base, [dict(ok, steps=[])], False)):
                with self.subTest(kind=kind, meta=meta, jobs=jobs), tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    run = root / "run.json"
                    run.write_text(json.dumps(meta))
                    record = root / "jobs.json"
                    record.write_text(json.dumps(dict(jobs=jobs)))
                    output = root / "output"
                    env = dict(os.environ, INPUT_PROFILE=profile, INPUT_RUN_ID=RUN,
                               INPUT_PRODUCER_SHA=PRODUCER, INPUT_ARTIFACT_SHA=DIGEST,
                               MOCK_RUN=str(run), MOCK_JOBS=str(record), GITHUB_OUTPUT=str(output),
                               GITHUB_REPOSITORY="E7G/xiaomi-latte-flash_tools")
                    result = subprocess.run(["bash", "-c", mock_gh, "test", kind], cwd=ROOT,
                                            env=env, text=True, capture_output=True)
                    self.assertEqual(result.returncode == 0, expect, result.stderr)
                    if expect:
                        pins = dict(line.split("=", 1) for line in output.read_text().splitlines())
                        self.assertEqual(pins["release"], f"7.2.15-mipad2-integrated-{profile}")
                        self.assertEqual(pins["sha256"], DIGEST)
                    else:
                        self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
