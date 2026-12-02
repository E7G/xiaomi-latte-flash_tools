#!/usr/bin/env python3
"""Synthetic archive/receipt tests: no installation, real modules or boot files."""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from export_mipad2_trial_bundle import export
from select_mipad2_image_kernel import select
from verify_mipad2_trial_bundle import verify as verify_trial

SOURCE=select("r33")["source_commit"]
RELEASE=select("r33")["kernelrelease"]
PIN="e"*64
IMAGE=b"Synthetic kernel fixture"
CONFIG=b"CONFIG_MODULE_SIG=y\n"


@unittest.skipUnless(shutil.which("zstd"), "zstd required")
class TrialBundleTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.out=self.root/"out/trial.tar"
        self.proof=self.root/"proof"
        self.proof.mkdir()
        self.manifest=self.root/"manifest.json"
        self.package=self.root/"input.pkg.tar.zst"
        self.prefix=f"usr/lib/modules/{RELEASE}/"
        self.files={
            "usr/local/sbin/unrelated-rootfs-hook": b"tool must not leave this package",
            "etc/pacman.d/hooks/ignore.hook": b"never a trial payload",
            "boot/EFI/not-a-real-key.key": b"fixture only",
            self.prefix+"vmlinuz": IMAGE,
            self.prefix+"config": CONFIG,
            self.prefix+"modules.builtin": b"",
            self.prefix+"modules.builtin.modinfo": b"",
            self.prefix+"modules.order": b"",
        }
        self.files.update({self.prefix+f"kernel/driver{n}.ko.zst":bytes([n]) for n in range(37)})
        self.info={"package_format":"source-ci", "kernelrelease":RELEASE,"package":str(self.package)}
        self.write_proof()

    def write_proof(self, status="0", pin=PIN, image=IMAGE, marker="R33_UNSIGNED_REJECTED=1"):
        (self.proof/"exit-status").write_text(status+"\n")
        (self.proof/"input.txt").write_text(
            f"PACKAGE_SHA256={pin}\nKERNEL_SHA256={hashlib.sha256(image).hexdigest()}\n"
            f"PACKAGE_MODULES=37\nPACKAGE_RELEASE={RELEASE}\n")
        (self.proof/"guest.clean.log").write_text(
            f"R33_KERNEL={RELEASE}\nR33_UEFI_GRUB_SELECTED=1\nR33_PMC_DEFAULT_OFF=1\n"
            f"{marker}\nR33_SIGNED_MODULE_LOADS=11\nR33_VM_PASS=1\n")

    def write_package(self):
        blob=io.BytesIO()
        with tarfile.open(fileobj=blob,mode="w") as tar:
            for name,data in self.files.items():
                entry=tarfile.TarInfo(name)
                entry.size=len(data)
                tar.addfile(entry,io.BytesIO(data))
        self.package.write_bytes(subprocess.check_output(["zstd","-qc"],input=blob.getvalue()))

    def run_export(self, source=SOURCE):
        self.write_package()
        with patch("prepare_r32_package_vm.verify",return_value=self.info) as verify, \
             patch("prepare_r32_package_vm.digest",return_value=PIN), \
             contextlib.redirect_stdout(io.StringIO()):
            export(self.manifest,source,PIN,self.proof,self.out)
            verify.assert_called_once_with(self.manifest,None,SOURCE,PIN)

    def test_export_only_kernel_and_modules_with_payload_digests(self):
        self.run_export()
        with tarfile.open(self.out) as archive:
            names=set(archive.getnames())
            self.assertEqual(len(names),43)
            self.assertIn("kernel/vmlinuz",names)
            self.assertIn("kernel/config",names)
            self.assertFalse(any(name.startswith(("usr/","boot/","etc/")) for name in names))
            self.assertFalse(any("unsigned" in name for name in names))
            self.assertEqual(archive.extractfile("kernel/vmlinuz").read(),IMAGE)
            self.assertEqual(archive.extractfile("kernel/config").read(),CONFIG)
            metadata=json.load(archive.extractfile("provenance.json"))
            self.assertEqual(metadata["kernelrelease"],RELEASE)
            self.assertEqual(metadata["package_sha256"],PIN)
            self.assertFalse(metadata["physical_hardware_verified"])
            self.assertEqual(set(metadata["sha256"]),names-{"provenance.json"})
            for name,digest in metadata["sha256"].items():
                self.assertEqual(hashlib.sha256(archive.extractfile(name).read()).hexdigest(),digest)
        with self.assertRaisesRegex(ValueError,"already exists"):
            self.run_export()

    def test_readback_fails_closed_on_changed_bytes_or_non_payload(self):
        self.run_export()
        trial_pin=hashlib.sha256(self.out.read_bytes()).hexdigest()
        result=verify_trial(self.out,trial_pin,PIN)
        self.assertEqual(result["kernel_sha256"],hashlib.sha256(IMAGE).hexdigest())
        self.assertEqual(result["verified_files"],42)
        with self.assertRaisesRegex(ValueError,"trial archive digest"):
            verify_trial(self.out,"a"*64,PIN)
        with self.assertRaisesRegex(ValueError,"trial provenance"):
            verify_trial(self.out,trial_pin,"a"*64)

        for name, mode, error in (
                ("kernel/config", "tamper", "member digest mismatch"),
                ("kernel/config", "duplicates", "unexpected or duplicate"),
                ("boot/efi", "extra", "unexpected or duplicate"),
                ("kernel/config", "symlink", "invalid trial member"),
                ("kernel/../config", "extra", "invalid trial member")):
            with self.subTest(name=name, mode=mode):
                bad=self.root/"modified.tar"
                with tarfile.open(self.out) as inp, tarfile.open(bad,"w") as out:
                    for item in inp:
                        if item.name==name and mode=="tamper":
                            item.size=3
                            out.addfile(item,io.BytesIO(b"bad"))
                        elif item.name==name and mode=="symlink":
                            item.type=tarfile.SYMTYPE
                            item.linkname="vmlinuz"
                            item.size=0
                            out.addfile(item)
                        else:
                            out.addfile(item,inp.extractfile(item))
                    if mode in {"duplicates","extra"}:
                        out.addfile(tarfile.TarInfo(name))
                with self.assertRaisesRegex(ValueError,error):
                    verify_trial(bad,hashlib.sha256(bad.read_bytes()).hexdigest(),PIN)

    def test_rejects_missing_proof_mismatch_and_wrong_alpm_release(self):
        for change,error in ((dict(status="1"),"did not pass"),
                             (dict(pin="d"*64),"did not verify"),
                             (dict(image=b"Different kernel"),"differs"),
                             (dict(marker="R33_UNSIGNED_UNEXPECTEDLY_LOADED=1"),"incomplete")):
            with self.subTest(change=change):
                self.write_proof(**change)
                with self.assertRaisesRegex(ValueError,error):
                    self.run_export()
                self.assertFalse(self.out.exists())
        self.write_proof()
        self.info["kernelrelease"]=select("r32")["kernelrelease"]
        with self.assertRaisesRegex(ValueError,"R33 source package|r33 source package"):
            self.run_export()
        with self.assertRaisesRegex(ValueError,"exact R33 trial source"):
            self.run_export(source=select("r32")["source_commit"])
        self.assertFalse(self.out.exists())

    def test_r34_payload_does_not_relabel_an_r33_receipt_or_archive(self):
        profile = "r34"
        pin = select(profile)
        self.write_package()
        with self.assertRaisesRegex(ValueError, "expected a r34 VM"):
            export(self.manifest, pin["source_commit"], PIN, self.proof, self.out, profile)
        self.assertFalse(self.out.exists())
        release = pin["kernelrelease"]
        self.files = {name.replace(RELEASE, release, 1): value for name, value in self.files.items()}
        self.info["kernelrelease"] = release
        self.write_package()
        inputs = self.proof / "input.txt"
        inputs.write_text(inputs.read_text().replace(RELEASE, release))
        console = self.proof / "guest.clean.log"
        console.write_text(console.read_text().replace(RELEASE, release).replace("R33_", "R34_"))
        with patch("prepare_r32_package_vm.verify", return_value=self.info) as check, \
             patch("prepare_r32_package_vm.digest", return_value=PIN), \
             contextlib.redirect_stdout(io.StringIO()):
            export(self.manifest, pin["source_commit"], PIN, self.proof, self.out, profile)
            check.assert_called_once_with(self.manifest, None, pin["source_commit"], PIN)
        digest = hashlib.sha256(self.out.read_bytes()).hexdigest()
        self.assertEqual(verify_trial(self.out, digest, PIN, profile)["kernelrelease"], release)
        with self.assertRaises(ValueError):
            verify_trial(self.out, digest, PIN, "r33")
        with self.assertRaises(ValueError):
            verify_trial(self.out, digest, PIN, "r32")

    def test_r36_cannot_use_the_r34_source_or_release(self):
        profile = "r36"
        pin = select(profile)
        predecessor = select("r34")
        self.files = {name.replace(RELEASE, predecessor["kernelrelease"], 1): value
                      for name, value in self.files.items()}
        self.info["kernelrelease"] = predecessor["kernelrelease"]
        self.write_package()
        with self.assertRaisesRegex(ValueError, "exact R36 trial source"):
            export(self.manifest, predecessor["source_commit"], PIN, self.proof, self.out, profile)
        with self.assertRaisesRegex(ValueError, "expected a r36 VM"):
            export(self.manifest, pin["source_commit"], PIN, self.proof, self.out, profile)
        self.assertFalse(self.out.exists())

    def test_refuses_path_traversal_under_module_tree(self):
        self.files[self.prefix+"kernel/../unexpected.ko.zst"]=b"Synthetic bad path"
        with self.assertRaisesRegex(ValueError,"bad input provenance"):
            self.run_export()
        self.assertFalse(self.out.exists())


if __name__=="__main__":
    unittest.main()
