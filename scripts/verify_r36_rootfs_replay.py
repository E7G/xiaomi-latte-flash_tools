#!/usr/bin/env python3
"""Resolve and check the historical R36 package inputs without installing anything."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import tarfile
from urllib.parse import quote


INVENTORY = Path(__file__).resolve().parents[1] / "kernel/replay/r36-rootfs-packages.txt"
INVENTORY_SHA = "10a39b54a47a419afefd32d366612896e9869300e881e31f55f67af743466365"
DATE = "2026/12/02"
SNAPSHOTS = (
    ("core", f"https://archive.archlinux.org/repos/{DATE}/core/os/x86_64",
     "020dace0154e6f290d551472341ccfdd7c0414de2c0e4bd23c1621850f0c225f", 130516),
    ("extra", f"https://archive.archlinux.org/repos/{DATE}/extra/os/x86_64",
     "6f6ed8721ac719387931c22d9e392f33d5de08038024f68ef3f0934f6858d475", 9076693),
    ("archlinuxcn", f"https://archive.repo.archlinuxcn.org/repos/{DATE}/x86_64",
     "993f7181d8754aa144396936f15229614d7b32208a983ed6107362ed05418620", 1459273),
)
GNOME_NAME = "gnome-shell"
GNOME = {
    "version": "1:51.2-1", "repo": "replay",
    "filename": "gnome-shell-1:51.2-1-x86_64.pkg.tar.zst",
    "sha256": "69a674a2b8a603664e2c3300e3187c103469d111c58c002c7f997e123fc9b7cd",
    "size": 2067415,
    "signature_sha256": "50512c7299a29e4aeb1159ad384a116dde30a824827c233a1bfda51793a9bbc8",
    "signature_fingerprint": "83BC8889351B5DEBBB68416EB8AC08600F108CDF",
}
KERNEL_NAME = "linux-latte-integrated-7-2"
KERNEL = {
    "version": "7.2.15_mipad2_integrated_r36.r20261202142147.gc534c236182f-1",
    "source_commit": "c534c236182f4b9dd87946bd8158e8f8bff84289",
    "original_alpm_sha256": "6a348bc686ef108f5ece6699a555eb87f194e5b3bb027c1ad14474ac13a4b815",
}
COUNTS = {"core": 167, "extra": 521, "archlinuxcn": 6, "replay": 1}
SHA = re.compile(r"[0-9a-f]{64}")
NAME = re.compile(r"[A-Za-z0-9@._+-]+")
VERSION = re.compile(r"[A-Za-z0-9:._+~\-]+")
ALPM = re.compile(r"[A-Za-z0-9@.:_+~\-]+\.pkg\.tar\.(?:zst|xz|gz)")


def require(ok, why):
    if not ok:
        raise ValueError(why)


def pinned_bytes(path, sha, size=None):
    require(not path.is_symlink() and path.is_file(), f"not a regular input: {path}")
    with path.open("rb") as stream:
        payload = stream.read(size + 1) if size is not None else stream.read()
    require((size is None or len(payload) == size) and hashlib.sha256(payload).hexdigest() == sha,
            f"size or SHA-256 mismatch: {path.name}")
    return payload


def inventory(data):
    result = {}
    for line in data.decode("ascii").splitlines():
        fields = line.split(" ")
        require(len(fields) == 2, "inventory row must have name and version")
        name, version = fields
        require(NAME.fullmatch(name) and VERSION.fullmatch(version) and name not in result,
                f"invalid or duplicate inventory name {name!r}")
        result[name] = version
    require(len(result) == 696 and result.get(KERNEL_NAME) == KERNEL["version"] and
            result.get(GNOME_NAME) == GNOME["version"], "wrong R36 inventory")
    return result


def desc(data):
    fields = {}
    for block in data.rstrip().split("\n\n"):
        key, *values = block.splitlines()
        require(key not in fields and re.fullmatch(r"%[A-Z0-9]+%", key),
                "invalid or duplicate field in repository record")
        fields[key] = values
    wanted = ("%NAME%", "%VERSION%", "%FILENAME%", "%SHA256SUM%", "%CSIZE%")
    require(all(len(fields.get(k,[])) == 1 for k in wanted), "missing catalog metadata")
    return [fields[k][0] for k in wanted]


def index(path, sha, size, names):
    import io
    data = pinned_bytes(path, sha, size)
    entries = {}
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as archive:
        for member in archive:
            field = PurePosixPath(member.name)
            if field.name != "desc":
                continue
            require(len(field.parts) == 2 and not field.is_absolute() and ".." not in field.parts
                    and member.isfile() and 0 < member.size < 131072, "invalid repository record")
            with archive.extractfile(member) as record:
                name, version, filename, digest, csize = desc(record.read().decode())
            if name not in names:
                continue
            require(name not in entries and VERSION.fullmatch(version) and ALPM.fullmatch(filename)
                    and SHA.fullmatch(digest) and csize.isascii() and csize.isdecimal()
                    and 0 < int(csize) < 2**32, f"invalid archive metadata for {name}")
            entries[name] = dict(version=version, filename=filename, sha256=digest, size=int(csize))
    return entries


def resolve(database_dir):
    requested = inventory(pinned_bytes(INVENTORY, INVENTORY_SHA, 13646))
    remaining = set(requested) - {GNOME_NAME, KERNEL_NAME}
    entries = {}
    mirrors = {}
    for repo, server, sha, size in SNAPSHOTS:
        mirrors[repo] = dict(url=f"{server}/{repo}.db", sha256=sha, size=size)
        catalog = index(database_dir / f"{repo}.db", sha, size, remaining)
        for name, row in catalog.items():
            require(row["version"] == requested[name], f"snapshot version differs: {name}")
            url = f"{server}/{quote(row['filename'], safe='')}"
            entries[name] = dict(**row, repo=repo, url=url, signature_url=url+".sig")
        remaining -= catalog.keys()
    require(not remaining, f"missing snapshot inputs: {sorted(remaining)}")
    base = "https://archive.archlinux.org/packages/g/gnome-shell"
    url = f"{base}/{quote(GNOME['filename'], safe='')}"
    entries[GNOME_NAME] = dict(**GNOME, url=url, signature_url=url+".sig")
    require(dict(Counter(x["repo"] for x in entries.values())) == COUNTS, "repository totals differ")
    return dict(inventory_sha256=INVENTORY_SHA, snapshots=mirrors, packages=entries, kernel=KERNEL)


def verify_cache(manifest, cache):
    """Verify all available package bytes without interpreting or installing a package."""
    missing = []
    for name, entry in sorted(manifest["packages"].items()):
        digest = entry["sha256"]
        path = cache / digest
        if not path.exists() and not path.is_symlink():
            missing.append(name)
            continue
        require(not path.is_symlink() and path.is_file() and path.stat().st_size == entry["size"],
                f"invalid cache file for {name}")
        with path.open("rb") as stream:
            actual = hashlib.file_digest(stream, "sha256").hexdigest()
        require(actual == digest, f"cached SHA-256 mismatch: {name}")
    return missing


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database_dir", type=Path, help="directory containing core.db, extra.db and archlinuxcn.db")
    parser.add_argument("--manifest", action="store_true", help="print JSON URLs, byte sizes and digests")
    parser.add_argument("--package-cache", type=Path, help="require all 695 packages verified; names are their SHA-256")
    args = parser.parse_args()
    try:
        manifest = resolve(args.database_dir)
        if args.package_cache:
            require(args.package_cache.is_dir(), "package cache directory not found")
            missing = verify_cache(manifest, args.package_cache)
            require(not missing, f"{len(missing)} package inputs absent: {', '.join(missing[:8])}")
    except (OSError, ValueError, tarfile.TarError) as error:
        parser.exit(1, f"R36 replay input rejected: {error}\n")
    if args.manifest:
        print(json.dumps(manifest, indent=2, sort_keys=True))
    else:
        scope = "byte-verified" if args.package_cache else "catalog-resolved"
        print(f"R36: 695 {scope} fixed packages, plus the pinned independent kernel source")


if __name__ == "__main__":
    main()
