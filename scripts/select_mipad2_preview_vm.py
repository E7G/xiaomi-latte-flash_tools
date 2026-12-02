#!/usr/bin/env python3
"""Select the exact package or compressed USB input for an isolated UEFI test."""
import argparse
import re

from select_mipad2_image_kernel import PROFILES, select


R32 = {
    "package": ("46117291288", "12917a10afa37dbb9e041f7d8316cf008a4f15e5",
                "d7e2791f5e1d5c449213ecbe4ebd5629da4181c45e0cfddcc908b3024da40b47"),
    "usb": ("46122185819", "76934be708fb83bd266fe2a99db01f168649cc88",
            "c6f06a54c2d3482de4b671f37e64eb5a41648addb5b299586410f0332ddc5c88"),
}


def resolve(kind, profile, run="", producer_sha="", sha256=""):
    pin = select(profile)
    if kind not in R32:
        raise ValueError("expected a package or USB fixture")
    if profile == "r32":
        if any((run, producer_sha, sha256)):
            raise ValueError("the R32 replay accepts only its retained inputs")
        run, producer_sha, sha256 = R32[kind]
    if not re.fullmatch(r"[1-9][0-9]{0,15}", run):
        raise ValueError("expected the full numeric image producer run ID")
    if not re.fullmatch(r"[0-9a-f]{40}", producer_sha):
        raise ValueError("expected the exact Flash Tools workflow source SHA")
    if not re.fullmatch(r"[0-9a-f]{64}", sha256):
        raise ValueError("expected the independently supplied artifact SHA-256")

    if kind == "package":
        artifact = "xiaomi-latte-cachyos-kernel"
        receipt = f"mipad2-7215-{profile}-package-vm-receipt"
    else:
        artifact = "mipad2-7215-usb-preview-not-for-production" + pin["artifact_suffix"]
        receipt = "mipad2-7215-usb-rootfs-vm-receipt" + pin["artifact_suffix"]
    return {
        "profile": profile, "run": run, "producer_sha": producer_sha,
        "sha256": sha256, "source": pin["source_commit"],
        "release": pin["kernelrelease"], "artifact": artifact, "receipt": receipt,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=R32)
    parser.add_argument("--profile", required=True, choices=PROFILES)
    parser.add_argument("--run", default="")
    parser.add_argument("--producer-sha", default="")
    parser.add_argument("--sha256", default="")
    args = parser.parse_args()
    try:
        fields = resolve(args.kind, args.profile, args.run, args.producer_sha, args.sha256)
    except ValueError as exc:
        parser.error(str(exc))
    for key, value in fields.items():
        print(f"{key}={value}")


if __name__ == "__main__":
    main()
