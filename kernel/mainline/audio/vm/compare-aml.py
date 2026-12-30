#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare only the I2C serial bus descriptors, not entire ACPI methods."""
import hashlib
from pathlib import Path
import sys

cases = {
    "tablet": (b"WBUF", 33, "0c1f5d09fca291570bd4bf7fc9dde82d1904b0bc819ffc8ebeb4f565bc07f893"),
    "s-form": (b"SBUF", 99, "e7eb547500504479113baf951a043d563350fd6eb0902210fa7f0170c94a60ef"),
}
if len(sys.argv) not in (2, 3):
    sys.exit("Usage: compare-aml.py VM_RESULTS [LOCAL_DSDT.aml]")
if len(sys.argv) == 3:
    raw = Path(sys.argv[2]).read_bytes()
    if hashlib.sha256(raw).hexdigest() != "fe557b8b9d4b71a0d9cd443cf8a6d95e42ff6d9fb155bb1c15e9e12a78a70536":
        sys.exit("Not the reference DSDT")
    raw = raw[raw.index(b"RTK3\x08_ADR"):]
for name, (buf, length, digest) in cases.items():
    data = (Path(sys.argv[1]) / (name + ".aml")).read_bytes()
    tag = b"\x8e\x1e\x00"
    start = data.index(tag, data.index(b"RTK3"))
    payload = data[start:start + length]
    if data.count(tag) != length // 33 or hashlib.sha256(payload).hexdigest() != digest:
        sys.exit(f"Changed {name} I2C serial resource(s)")
    if len(sys.argv) == 3:
        pos = raw.index(tag, raw.index(buf))
        if raw[pos:pos + length] != payload:
            sys.exit(f"Reference mismatch: {name}")
    print(f"{name}: {length} I2C resource bytes matched")
