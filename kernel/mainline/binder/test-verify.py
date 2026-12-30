#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Exercise ML2 acceptance and refusal in a private copy, never write the input ZIP."""

import argparse
import os
import runpy
import subprocess
import tempfile
from pathlib import Path

lab = runpy.run_path(str(Path(__file__).with_name("verify.py")))
need = lab["need"]


def reject(message, action):
    try:
        action()
    except ValueError as exc:
        if message not in str(exc):
            raise
        print("PASS: refused " + message)
        return
    raise SystemExit("Unexpected acceptance: " + message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument("--sha256", default=lab["PIN"])
    args = parser.parse_args()
    need(os.geteuid() != 0 and args.sha256, "use an ordinary user and a trusted digest")
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        root = tmp / "lab"
        reject("wrong ZIP digest", lambda: lab["unpack"](args.zip, "0" * 64, root))
        lab["unpack"](args.zip, args.sha256.removeprefix("sha256:"), root)
        stage = lab["verify"](root, tmp)
        vm = root / "vm"
        for name, marker, reason in (
            ("ipc/qemu.log", b"ML2_BINDER_IPC_ROUNDTRIP_OK", "raw log qemu.log"),
            ("no-udc/log", b"ML2_SWITCH_ROOT_PASS", "raw log log"),
            ("rollback/first.serial.log", b"ML2_SWITCH_ROOT_PASS", "raw log first.serial.log"),
            ("rollback/second.serial.log", b"QUAL_LPAT31_PASS=1", "raw log second.serial.log"),
            ("ipc/guest.txt", b"ML2_BINDER_IPC_ROUNDTRIP_OK", "log guest.txt"),
            ("ipc/result.txt", b"anbox-hwbinder", "ipc marks"),
            (
                "rollback/first.clean.log",
                b"QUAL_ONE_SHOT_CONSUMED=1",
                "log first.clean.log",
            ),
            (
                "rollback/second.clean.log",
                b"QUAL_LPAT31_PASS=1",
                "log second.clean.log",
            ),
            ("rollback/second.env", b"next_entry=", "env second"),
            ("rollback/first.grubenv", b"saved_entry=", "wrong consumed grubenv"),
            (
                "no-udc/console",
                b"ML2: early ACM unavailable",
                "missing no-UDC evidence",
            ),
        ):
            path = vm / name
            data = path.read_bytes()
            need(marker in data, "missing test fixture")
            path.write_bytes(data.replace(marker, b"stale", 1))
            reject(reason, lambda: lab["check_logs"](vm))
            path.write_bytes(data)
        # Directly probe the initrd reader, bypassing the outer ZIP and image
        # hashes so the negative tests cannot pass on a checksum shortcut.
        raw = (vm / "slot/initramfs-serial.img").read_bytes()
        reject("invalid newc header", lambda: lab["newc"](raw[:6] + b"-" + raw[7:]))
        early, packed = lab["newc"](raw)
        main = subprocess.check_output(["zstd", "-dq"], input=packed)
        header = raw[: -len(packed)]
        image = tmp / "candidate.img"

        def check():
            lab["check_initrd"](image, tmp / "recipe/arch", stage, tmp)

        for name, (_, module) in early.items():
            if name.endswith(".ko.zst"):
                need(
                    len(module) > 10 and header.count(module) == 1,
                    "invalid embedded fixture",
                )
                bad = module[:-1] + bytes([module[-1] ^ 1])
                image.write_bytes(header.replace(module, bad) + packed)
                reject("embedded module mismatch " + name, check)
        for marker, reason in (
            (b"Mi Pad 2 early USB serial console", "wrong serial file"),
            (b"Mi Pad 2 USB Serial", "wrong serial file"),
            (
                b"/usr/lib/systemd/system/mipad2-initrd-usb-serial.service",
                "bad boot link",
            ),
        ):
            need(marker in main, "missing serial fixture")
            edited = main.replace(marker, b"X" * len(marker), 1)
            image.write_bytes(header + subprocess.check_output(["zstd", "-q", "-c"], input=edited))
            reject(reason, check)
        image.write_bytes(raw[:-128])
        reject("bad initramfs zstd", check)
        print("ML2_NEGATIVE_PASS")


if __name__ == "__main__":
    main()
