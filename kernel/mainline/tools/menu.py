#!/usr/bin/env python3
"""Render a separate ML1 boot entry from a known Mi Pad 2 LPAT31 stanza."""
import argparse
from pathlib import Path
import re
import uuid

LPAT31 = "7.2.15-mipad2-integrated-lpat31"
ML1 = "7.4.0-mipad2-ml1"
SAVED = "mipad2-7215-lpat31-once"
TRIAL = "mipad2-740-ml1-once"
PREFIX = "($testroot)/@/var/lib/mipad2-kernel/"
BOARD_FLAGS = (
    "rootfstype=btrfs", "rw", "rootflags=subvol=@", "rootwait",
    "console=ttyGS0,115200n8", "console=tty0", "consoleblank=0",
    "loglevel=4", "printk.time=1", "log_buf_len=1M", "nmi_watchdog=1",
    "softlockup_panic=1", "hung_task_panic=1", "oops=panic", "panic=15",
    "i915.enable_fbc=0", "i915.enable_psr=0", "plymouth.enable=0",
)

def render(custom: str, root_uuid: str):
    if str(uuid.UUID(root_uuid)) != root_uuid:
        raise ValueError("expect a canonical Btrfs root UUID")
    if TRIAL in custom or (PREFIX + ML1 + "/") in custom:
        raise ValueError("candidate already exists; no replacement is allowed")
    entries = [i for i, line in enumerate(custom.splitlines())
               if re.fullmatch(r"menuentry '[^']+' --id " + SAVED + r" \{", line)]
    if len(entries) != 1:
        raise ValueError("expected exactly one known LPAT31 menu ID")
    cfg = custom.splitlines()[entries[0]:entries[0] + 6]
    if len(cfg) != 6:
        raise ValueError("incomplete LPAT31 entry")
    tokens = [line.split() for line in cfg[1:]]
    search = ["search", "--no-floppy", "--fs-uuid", "--set=testroot", root_uuid]
    old = PREFIX + LPAT31 + "/"
    new = PREFIX + ML1 + "/"
    expected = [
        ["insmod", "btrfs"], search,
        ["linux", old + "vmlinuz", "root=UUID=" + root_uuid, *BOARD_FLAGS],
        ["initrd", old + "initramfs-serial.img"], ["}"],
    ]
    if tokens != expected or cfg[5] != "}":
        raise ValueError("LPAT31 entry, boot flags or mounted-root identity changed")
    result = [
        f"menuentry 'Mi Pad 2 7.4 ML1 one-shot trial' --id {TRIAL} {{",
        "    " + " ".join(expected[0]),
        "    " + " ".join(search),
        "    " + " ".join(["linux", new + "vmlinuz", *expected[2][2:], "module.sig_enforce=1"]),
        "    initrd " + new + "initramfs-serial.img",
        "}",
    ]
    return "\n".join(result) + "\n"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("read_only_baseline", type=Path)
    parser.add_argument("expected_root_uuid")
    args = parser.parse_args()
    try:
        print(render(args.read_only_baseline.read_text(), args.expected_root_uuid), end="")
    except (OSError, ValueError) as exc:
        parser.exit(1, f"ML1 slot not emitted: {exc}\n")

if __name__ == "__main__":
    main()
