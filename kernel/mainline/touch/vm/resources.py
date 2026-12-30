#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Check the two Windows touch resource triples, not a complete ACPI table."""
import hashlib
from pathlib import Path
import sys

data = Path(sys.argv[1]).read_bytes()
if (data[:4] not in (b"DSDT", b"SSDT") or
        int.from_bytes(data[4:8], "little") != len(data) or sum(data) % 256):
    sys.exit("Invalid AML table")
for node, digest in (
    (b"TCSE", "60265043f21e3c3dbe6920b4df0b9013b55e29a35732d6f60453217f94f85cab"),
    (b"TCSD", "38986874bfe9d7bb011eacec0d081ef6bec9e0b4cd7cd6d5e7ff01f8c3c63321"),
):
    start = data.find(node)
    offset = data.find(b"\x8e\x1e\x00", start, start + 200)
    if start < 0 or offset < 0 or hashlib.sha256(data[offset:offset + 103]).hexdigest() != digest:
        sys.exit(f"Unexpected {node.decode()} I2C/GPIO resources")
    print(f"{node.decode()}: 103 I2C/GPIO resource bytes match")
