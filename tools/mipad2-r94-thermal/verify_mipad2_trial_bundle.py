#!/usr/bin/env python3
"""Read and verify the inert Mi Pad 2 trial tar without extracting anything."""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import tarfile

from select_mipad2_image_kernel import TRIAL_PROFILES, select_trial

SHA256 = re.compile(r"[0-9a-f]{64}")
COMPONENT = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]*")


def check(condition, description):
    if not condition:
        raise ValueError(description)


def unique_object(pairs):
    value = {}
    for key, entry in pairs:
        check(key not in value, f"duplicate manifest key: {key}")
        value[key] = entry
    return value


def verify(archive, archive_pin, package_pin, profile="r33"):
    pin = select_trial(profile)
    prefix = f"modules/{pin['kernelrelease']}/"
    required = {"kernel/config", "kernel/vmlinuz",
                *(prefix + name for name in ("modules.builtin", "modules.builtin.modinfo", "modules.order"))}
    check(SHA256.fullmatch(archive_pin) and SHA256.fullmatch(package_pin),
          "supply two independent SHA-256 pins")
    files = {}
    modules = set()
    meta = None
    with archive.open("rb") as stream:
        check(hashlib.file_digest(stream, "sha256").hexdigest() == archive_pin, "trial archive digest mismatch")
        stream.seek(0)
        with tarfile.open(fileobj=stream, mode="r:") as tar:
            for member in tar:
                name = member.name
                parts = PurePosixPath(name).parts
                check(member.isfile() and parts and all(COMPONENT.fullmatch(part) for part in parts)
                      and name == "/".join(parts), f"invalid trial member: {name}")
                if name == "provenance.json":
                    check(meta is None and 0 < member.size <= 65536, "invalid provenance member")
                    with tar.extractfile(member) as data:
                        meta = json.load(data, object_pairs_hook=unique_object)
                    continue
                module = name.startswith(prefix + "kernel/") and name.endswith(".ko.zst")
                check((module or name in required) and name not in files, f"unexpected or duplicate trial file: {name}")
                check(not (module or name.startswith("kernel/")) or member.size > 0, f"empty trial file: {name}")
                with tar.extractfile(member) as data:
                    files[name] = hashlib.file_digest(data, "sha256").hexdigest()
                if module:
                    modules.add(name)
        stream.seek(0)
        check(hashlib.file_digest(stream, "sha256").hexdigest() == archive_pin, "trial archive changed during verification")
    check(required <= set(files) and len(modules) == 37, f"incomplete {profile} payload")
    expected = dict(schema=1, source_commit=pin["source_commit"], package_sha256=package_pin,
                    kernelrelease=pin["kernelrelease"], vm_signed_modules_loaded=11,
                    packaged_modules=37, physical_hardware_verified=False,
                    scope="offline-kernel-only-preview-no-installer", sha256=files)
    check(isinstance(meta, dict) and meta == expected and meta["physical_hardware_verified"] is False
          and type(meta["schema"]) is int, "trial provenance or member digest mismatch")
    return {"archive_sha256": archive_pin, "package_sha256": package_pin,
            "source_commit": pin["source_commit"], "kernelrelease": pin["kernelrelease"],
            "kernel_sha256": files["kernel/vmlinuz"], "verified_files": len(files),
            "packaged_modules": len(modules), "physical_hardware_verified": False}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("archive", type=Path)
    p.add_argument("--archive-sha256", required=True)
    p.add_argument("--package-sha256", required=True)
    p.add_argument("--profile", choices=TRIAL_PROFILES, default="r33")
    args = p.parse_args()
    try:
        receipt = verify(args.archive, args.archive_sha256, args.package_sha256, args.profile)
    except (OSError, ValueError, tarfile.TarError) as error:
        p.exit(1, f"trial verification failed: {error}\n")
    print(json.dumps(receipt, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
