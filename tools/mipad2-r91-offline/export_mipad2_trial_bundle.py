#!/usr/bin/env python3
"""Export a VM-qualified kernel and modules, without an installer or boot hooks."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import tarfile
import tempfile

from prepare_r32_package_vm import check, extract_package
from select_mipad2_image_kernel import TRIAL_PROFILES, select_trial


def sha(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def read_proof(receipt, pin, profile="r33"):
    selected = select_trial(profile)
    marker = profile.upper()
    check((receipt / "exit-status").read_text().splitlines() == ["0"], "VM check did not pass")
    fields = {}
    for line in (receipt / "input.txt").read_text().splitlines():
        name, value = line.split("=", 1)
        check(name not in fields, "duplicate VM input field")
        fields[name] = value
    check(fields.get("PACKAGE_SHA256") == pin, "VM did not verify this package")
    check(fields.get("PACKAGE_RELEASE") == selected["kernelrelease"], f"expected a {profile} VM")
    check(fields.get("PACKAGE_MODULES") == "37", "unexpected VM module count")
    check(re.fullmatch(r"[0-9a-f]{64}", fields.get("KERNEL_SHA256", "")), "invalid VM kernel digest")
    serial = set((receipt / "guest.clean.log").read_text().splitlines())
    required = {
        f"{marker}_UEFI_GRUB_SELECTED=1", f"{marker}_KERNEL={fields['PACKAGE_RELEASE']}",
        f"{marker}_PMC_DEFAULT_OFF=1", f"{marker}_PMC_POST_DEFAULT_OFF=1", f"{marker}_PSS_DEFAULT_OFF=1", f"{marker}_UNSIGNED_REJECTED=1",
        f"{marker}_SIGNED_MODULE_LOADS=11", f"{marker}_VM_PASS=1",
    }
    failures = (f"{marker}_FAILURE=", f"{marker}_UNSIGNED_UNEXPECTEDLY_LOADED=")
    check(required <= serial and not any(line.startswith(failures) for line in serial),
          f"{profile} VM proof is incomplete")
    return fields


def export(manifest, source, pin, receipt, output, profile="r33"):
    check(source == select_trial(profile)["source_commit"], f"expected the exact {profile.upper()} trial source")
    check(not output.exists(), "trial output already exists")
    fields = read_proof(receipt, pin, profile)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="mipad2-trial-", dir=output.parent) as temp:
        tmp = Path(temp)
        work = tmp / "tree"
        kern, modules, count, release = extract_package(manifest, source, pin, work, profile)
        check(sha(kern) == fields["KERNEL_SHA256"], f"kernel differs from the booted {profile}")
        config = work / "config"
        check(config.is_file(), "package kernel configuration is missing")
        payload = {"kernel/vmlinuz": kern, "kernel/config": config}
        for path in sorted(p for p in modules.rglob("*") if p.is_file()):
            payload[f"modules/{release}/{path.relative_to(modules).as_posix()}"] = path
        metadata = {
            "schema": 1,
            "source_commit": source,
            "package_sha256": pin,
            "kernelrelease": release,
            "vm_signed_modules_loaded": 11,
            "packaged_modules": count,
            "physical_hardware_verified": False,
            "scope": "offline-kernel-only-preview-no-installer",
            "sha256": {name: sha(path) for name, path in payload.items()},
        }
        meta = tmp / "provenance.json"
        meta.write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n")
        payload["provenance.json"] = meta
        archive = tmp / output.name
        with tarfile.open(archive, "w") as tar:
            for name, path in sorted(payload.items()):
                member = tar.gettarinfo(path, arcname=name)
                check(member.isfile(), "non-regular file in trial output")
                member.uid = member.gid = member.mtime = 0
                member.uname = member.gname = "root"
                member.mode = 0o644
                with path.open("rb") as stream:
                    tar.addfile(member, stream)
        # Link from the same filesystem; an existing output is never overwritten.
        output.hardlink_to(archive)
    print(f"{sha(output)}  {output.name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("source")
    parser.add_argument("pin")
    parser.add_argument("receipt", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--profile", choices=TRIAL_PROFILES, default="r33")
    a = parser.parse_args()
    try:
        export(a.manifest, a.source, a.pin, a.receipt, a.output, a.profile)
    except (OSError, ValueError, tarfile.TarError) as exc:
        parser.exit(1, f"trial bundle refused: {exc}\n")


if __name__ == "__main__":
    main()
