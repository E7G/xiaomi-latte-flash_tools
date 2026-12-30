#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare the 70-byte I2C+GPIO resource template, not the whole AML."""
import hashlib
from pathlib import Path
import sys

data = Path(sys.argv[1]).read_bytes()
if data[:4] not in (b"SSDT", b"DSDT") or int.from_bytes(data[4:8], "little") != len(data) or sum(data) % 256:
    sys.exit("Invalid AML table")
# ANF1 has both HID and CID, followed by an optional DDN.
name = data.index(b"ANF1")
offset = data.index(b"\x8e\x1e\x00", name, name + 128)
resource = data[offset:offset + 70]
if hashlib.sha256(resource).hexdigest() != "e17bd2da059943aae361c153d07b06ecb709075f3002371992822a3a86a78a4b":
    sys.exit("Unexpected ANF1 I2C/GPIO template")
print("ANF1: 70 resource bytes match")
