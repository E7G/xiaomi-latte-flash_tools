#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Exercise the association checks even if a checksum list was regenerated."""
from pathlib import Path
import runpy
import sys

verify = runpy.run_path(str(Path(__file__).with_name("verify-pair.py")))
rel = verify["REL"]
check = verify["check"]
art = Path(sys.argv[1])
image = (art / f"vmlinuz-{rel}").read_bytes()
config = (art / f"config-{rel}").read_bytes()
cert = (art / "module-cert.der").read_bytes()
check(image, config, cert)
for label, inputs, error in (
    ("wrong kernel", (bytes(1024), config, cert), "not a Linux bzImage"),
    ("config", (image, config + b"# stale\n", cert), "configuration differs"),
    ("certificate", (image, config, cert[::-1]), "module certificate missing"),
):
    try:
        check(*inputs)
    except ValueError as exc:
        if not str(exc).startswith(error):
            raise
        print(f"Rejected {label}: {exc}")
    else:
        sys.exit(f"Incorrectly accepted {label}")
