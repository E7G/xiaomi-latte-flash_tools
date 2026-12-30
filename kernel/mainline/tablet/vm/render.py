#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Render the tablet return guard inside the private QEMU fixture only."""
import os
from pathlib import Path
import runpy

here = Path(__file__).resolve().parent.parent
trial = runpy.run_path(str(here / "trial.py"))
root = Path("fit/@")
if os.geteuid() == 0 or not (root / "ML1-ROOT-AT").is_file() or root.resolve() != Path.cwd() / root:
    raise SystemExit("only the unprivileged ML1 test root is supported")
kernel = trial["KERNEL"]
release = trial["REL"]
digest = trial["digest"]
boot = "afe91386-129a-4daf-a03e-790e16150506"
receipt = root / (kernel / release / "receipt.json").relative_to("/")
receipt.write_bytes(Path("ml1-modules").read_bytes())
pins = {path: digest((root / path.relative_to("/")).read_bytes())
        for path in (kernel / trial["STABLE"] / "vmlinuz", kernel / trial["STABLE"] / "initramfs-serial.img")}
pins[Path("/boot/grub/grub.cfg")] = digest(Path("grub.cfg").read_bytes())
pins[trial["ENV"]] = trial["ORIGINAL"][trial["ENV"]]


def serial(entry):
    return entry.replace("console=ttyGS0,115200n8 console=tty0", "console=ttyS0,115200 systemd.log_target=console")


entry = serial(Path("trial").read_text()).replace(
    " module.sig_enforce=1\n", " systemd.wants=guest-proof.service systemd.show_status=yes"
    " systemd.log_color=no systemd.imds=no systemd.journald.forward_to_console=1 module.sig_enforce=1\n")
name = trial["NAME"]
targets = [trial["HELPER"], trial["UNITS"] / (name + ".timer"), trial["UNITS"] / (name + ".service")]
templates = {p: (here / "console" / p.name).read_text() for p in targets}
menu, files = trial["render"](serial(Path("baseline").read_text()).encode(), entry,
                              digest(receipt.read_bytes()), boot, pins, templates)
Path("custom.cfg").write_bytes(menu)
for path, content in files.items():
    # Only the VM sees a USB disk and QEMU. Keep all checks and exact hashes.
    data = content.replace(b"ConditionVirtualization=no", b"ConditionVirtualization=qemu\nConditionPathExists=/ML1-ROOT-AT")
    data = data.replace(b"/dev/mmcblk0p", b"/dev/sda")
    target = root / path.relative_to("/")
    with target.open("xb") as f:
        f.write(data)
    target.chmod(0o644)
