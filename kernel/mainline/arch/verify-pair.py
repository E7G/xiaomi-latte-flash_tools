#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Check ML1 bzImage/config/certificate pairing, not the publisher's identity."""
from pathlib import Path
import gzip
import struct
import subprocess
import sys

REL = "7.4.0-mipad2-ml1"


def check(image, config, cert):
    if image[0x202:0x206] != b"HdrS":
        raise ValueError("not a Linux bzImage")
    version = 0x200 + struct.unpack_from("<H", image, 0x20e)[0]
    if not image.startswith((REL + " ").encode(), version):
        raise ValueError("unexpected Linux release")
    offset, size = struct.unpack_from("<II", image, 0x248)
    offset += ((image[0x1f1] or 4) + 1) * 512
    payload = image[offset:offset + size]
    if len(payload) != size or not payload.startswith(b"\x28\xb5\x2f\xfd"):
        raise ValueError("expected the ML1 zstd kernel payload")
    elf = subprocess.check_output(["zstd", "-dq"], input=payload[:-4])
    if len(elf) != int.from_bytes(payload[-4:], "little") or not elf.startswith(b"\x7fELF"):
        raise ValueError("kernel payload size or ELF header mismatch")
    start = elf.index(b"IKCFG_ST\x1f\x8b") + 8
    end = elf.index(b"IKCFG_ED", start)
    if gzip.decompress(elf[start:end]) != config:
        raise ValueError("configuration differs from embedded IKCONFIG")
    if len(cert) < 256 or cert not in elf:
        raise ValueError("module certificate missing from this kernel")


if __name__ == "__main__":
    art = Path(sys.argv[1])
    try:
        check((art / f"vmlinuz-{REL}").read_bytes(), (art / f"config-{REL}").read_bytes(),
              (art / "module-cert.der").read_bytes())
    except (ValueError, OSError, struct.error, subprocess.CalledProcessError) as exc:
        sys.exit(f"ML1 pairing failed: {exc}")
    print("ML1: matched bzImage, embedded IKCONFIG and module certificate")
