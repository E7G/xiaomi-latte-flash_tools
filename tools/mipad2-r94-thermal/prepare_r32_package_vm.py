#!/usr/bin/env python3
"""Prepare an isolated VM input from the exact, verified source-ci ALPM package."""
import argparse
import hashlib
import shutil
import struct
import subprocess
import tarfile
from pathlib import Path, PurePosixPath

from resolve_kernel_artifact import digest, verify
from select_mipad2_image_kernel import PROFILES, select

MARKER = b"~Module signature appended~\n"


def check(condition, why):
    if not condition:
        raise ValueError(why)


def extract_package(manifest, source, pin, work, profile):
    expected = select(profile, source)
    release = expected["kernelrelease"]
    info = verify(manifest, None, expected["source_commit"], pin)
    check(info["package_format"] == "source-ci" and info["kernelrelease"] == release,
          f"expected the {profile} source package")
    package = Path(info["package"])
    work.mkdir()
    prefix = ("usr", "lib", "modules", release)
    root = work / "guest"
    modules = root.joinpath(*prefix)
    files = set()
    kern = work / "vmlinuz"
    with subprocess.Popen(["zstd", "-dc", "--", package], stdout=subprocess.PIPE) as z:
        with tarfile.open(fileobj=z.stdout, mode="r|") as tf:
            for item in tf:
                path = PurePosixPath(item.name)
                if path.parts[:4] != prefix or item.isdir():
                    continue
                check(item.isfile() and ".." not in path.parts, "bad input provenance")
                relative = PurePosixPath(*path.parts[4:])
                check(relative.parts, "expected a file beneath the module release")
                if str(relative) == "vmlinuz":
                    target = kern
                elif str(relative) == "config":
                    target = work / "config"
                elif relative.parts[0] == "kernel" and relative.name.endswith(".ko.zst"):
                    target = modules / relative
                    files.add(relative)
                elif str(relative) in {"modules.builtin", "modules.builtin.modinfo", "modules.order"}:
                    target = modules / relative
                else:
                    continue
                target.parent.mkdir(parents=True, exist_ok=True)
                with tf.extractfile(item) as stream, target.open("xb") as output:
                    shutil.copyfileobj(stream, output)
        while z.stdout.read(65536):
            pass
        check(z.wait() == 0, "could not decompress package")
    check(digest(package) == pin, "archive changed during preparation")
    check(kern.is_file() and len(files) == 37, "incomplete package module inventory")
    for name in ("modules.builtin", "modules.builtin.modinfo", "modules.order"):
        check((modules / name).is_file(), f"missing {name}")
    return kern, modules, len(files), release


def prepare(manifest, source, pin, work, profile="r32"):
    kern, modules, count, release = extract_package(manifest, source, pin, work, profile)
    root = work / "guest"
    erofs = modules / "kernel/fs/erofs/erofs.ko.zst"
    check(erofs.is_file(), "missing negative-control source")
    signed = subprocess.check_output(["zstd", "-dc", "--", erofs])
    check(signed.endswith(MARKER), "EROFS is not a signed input")
    end = len(signed) - len(MARKER)
    footer = signed[end - 12:end]
    sig_len, = struct.unpack(">I", footer[8:])
    elf_end = end - 12 - sig_len
    check(elf_end > 64 and sig_len > 0 and signed.startswith(b"\x7fELF"),
          "malformed signed control module")
    # The signed original remains intact; the unsigned copy never leaves the
    # disposable guest initramfs and must not load with enforcement active.
    (root / "unsigned-erofs.ko").write_bytes(signed[:elf_end])
    print(f"PACKAGE_SHA256={pin}")
    print(f"KERNEL_SHA256={hashlib.sha256(kern.read_bytes()).hexdigest()}")
    print(f"PACKAGE_MODULES={count}")
    print(f"PACKAGE_RELEASE={release}")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("source")
    p.add_argument("sha256")
    p.add_argument("work", type=Path)
    p.add_argument("--profile", choices=PROFILES, default="r32")
    a = p.parse_args()
    prepare(a.manifest, a.source, a.sha256, a.work, a.profile)
