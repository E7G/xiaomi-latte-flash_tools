#!/usr/bin/env python3
"""Verify the exact cloud LPAT31 archive used by the R94 fallback replay."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
RELEASE = "7.2.15-mipad2-integrated-lpat31"
SRC = "3f4956789e34da213332510246d565920a23578c"
BUNDLE = "6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1"
MANIFEST = "25f94e54c12627bbb2cccac5c50959e0c6c54607713f0a7996d86572f1dd719a"


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def digest(path):
    with path.open("rb") as data:
        return hashlib.file_digest(data, "sha256").hexdigest()


def verify(path):
    bundle = path / "mipad2-72-lpat31.tar.zst"
    m = path / "manifest.json"
    require(not bundle.is_symlink() and not m.is_symlink(), "linked fallback material")
    require(digest(bundle) == BUNDLE and digest(m) == MANIFEST, "wrong cloud fallback hashes")
    expect = json.loads(m.read_bytes())
    require(expect["kernelrelease"] == RELEASE and expect["source_commit"] == SRC
            and expect["module_count"] == 37 and expect["all_module_signatures_cryptographically_verified"]
            and expect["signature_negative_control_passed"], "wrong manifest identity")
    slot = f"var/lib/mipad2-kernel/{RELEASE}"
    modules = f"usr/lib/modules/{RELEASE}"
    manifest = f"{slot}/manifest.json"
    pins = dict(expect["files_sha256"], **{manifest: MANIFEST})
    all_paths = {PurePosixPath(k) for k in pins}
    dirs = {d.as_posix() for p in all_paths for d in p.parents} | {"usr", "var"}
    require(sum(p.suffix == ".zst" and p.name.endswith(".ko.zst") for p in all_paths) == 37, "wrong module count")
    seen = set()
    with tempfile.TemporaryDirectory(prefix="lpat31-fallback-") as tmp:
        t = Path(tmp)
        with subprocess.Popen(["zstd", "-qdc", "--", str(bundle)], stdout=subprocess.PIPE) as dec:
            with tarfile.open(fileobj=dec.stdout, mode="r|") as tar:
                for f in tar:
                    name = f.name.removeprefix("./").rstrip("/")
                    path = PurePosixPath(name)
                    require(not path.is_absolute() and ".." not in path.parts, "unsafe archive path")
                    if f.isdir():
                        require(path.as_posix() in dirs, f"unexpected directory: {name}")
                        continue
                    require(f.isfile() and name in pins and name not in seen and 0 < f.size <= 64 << 20,
                            f"unexpected member: {name}")
                    leaf = t / name
                    leaf.parent.mkdir(parents=True, exist_ok=True)
                    with tar.extractfile(f) as raw, leaf.open("xb") as out:
                        shutil.copyfileobj(raw, out)
                    require(digest(leaf) == pins[name], f"changed archive member: {name}")
                    seen.add(name)
            while dec.stdout.read(65536):
                pass
            require(dec.wait() == 0, "zstd decompression failed")
        require(seen == pins.keys(), "incomplete signed fallback inventory")
        cert = t / slot / "module-signing-public.x509"
        matching = importlib.util.spec_from_file_location("archived_cms", HERE / "verify-r94-lab-cms.py")
        c = importlib.util.module_from_spec(matching)
        matching.loader.exec_module(c)
        require(c.embedded_certificate(t / slot / "vmlinuz") == cert.read_bytes(), "kernel and public build cert differ")
        result = json.loads(subprocess.check_output([
            "python3", "-B", HERE / "kernel-provenance" / "mipad2_verify_release_modules.py",
            t / modules, cert, RELEASE]))
        require(result["modules_verified"] == 37 and result["signature_negative_control_passed"] is True
                and result["module_certificate_sha256"] == expect["module_certificate_sha256"], "fallback CMS proof incomplete")
        require(result["module_sha256"] == {k.removeprefix(modules + "/"): v for k, v in pins.items()
                                            if k.startswith(modules + "/") and k.endswith(".ko.zst")},
                "fallback module bytes changed")
    print(json.dumps({"cloud_source": SRC, "kernelrelease": RELEASE, "bundle_sha256": BUNDLE,
                      "manifest_sha256": MANIFEST, "modules_verified": 37,
                      "signature_negative_control_passed": True, "physical_boot_performed": False},
                     sort_keys=True))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("input_dir", type=Path)
    verify(cli.parse_args().input_dir)
