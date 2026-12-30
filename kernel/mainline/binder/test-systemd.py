#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Boot an authenticated ML2 ZIP with an Arch systemd test root; QEMU only."""

import argparse
import json
import os
import runpy
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
lab = runpy.run_path(str(HERE / "verify.py"))
need = lab["need"]
replace = runpy.run_path(str(HERE / "recipe.py"))["replace"]


def ml2(text):
    return text.replace("ml1", "ml2").replace("ML1", "ML2")


def prepare(recipe, stage):
    """Build a VM-only harness from checked-in templates, never code from the ZIP."""
    base = HERE.parent
    pins = HERE / "systemd.sha256"
    subprocess.run(["sha256sum", "--strict", "--quiet", "-c", pins], cwd=base, check=True)
    for line in pins.read_text().splitlines():
        name = line.split("  ", 1)[1]
        text = (base / name).read_text()
        if name == "tablet/trial.py":
            # Copy just the constants, digest/check helpers and pure renderer.
            text = (
                text[: text.index("def regular(")]
                + text[text.index("def render(") : text.index("def status(")]
            )
        out = recipe / ml2(name)
        out.parent.mkdir(exist_ok=True, parents=True)
        out.write_text(ml2(text))

    vm = recipe / "tablet/vm"
    subprocess.run(
        [
            "gcc",
            "-std=gnu11",
            "-O2",
            "-static",
            "-march=x86-64",
            "-Wall",
            "-Wextra",
            "-Werror",
            HERE / "ipc.c",
            "-o",
            vm / "ipc",
        ],
        check=True,
    )
    replace(vm / "make-root.sh", "OnActiveSec=105s", "OnActiveSec=125s")
    replace(
        vm / "make-root.sh",
        'touch "$root/ML2-ROOT-AT"',
        'install -m755 "$here/ipc" "$root/ipc"\ntouch "$root/ml2-guest"\ntouch "$root/ML2-ROOT-AT"',
    )
    service = "ExecStart=/usr/bin/bash /guest-proof"
    replace(vm / "guest-proof.service", service, service + "\nExecStart=/ipc")
    replace(
        vm / "check.sh",
        "ML2_SYSTEMD_ROOT_PASS ML2_CONSOLE_RETURN_VERIFIED",
        'ML2_SYSTEMD_ROOT_PASS "ML2_BINDER_V8 binder anbox-binder" "ML2_BINDER_V8 hwbinder anbox-hwbinder"\n'
        '    "ML2_BINDER_V8 vndbinder anbox-vndbinder" ML2_BINDER_IPC_ROUNDTRIP_OK ML2_CONSOLE_RETURN_VERIFIED',
    )

    modules = json.loads((stage / "artifacts/modules.json").read_text())["module_sha256"]
    names = sorted(Path(p).name.removesuffix(".ko.zst").replace("-", "_") for p in modules)
    need(len(names) == len(set(names)) == 37, "expected 37 unique modules")
    (vm / "ml2-modules").write_text("".join(n + "\n" for n in names))
    # Use the already verified and indexed tree. Bypass the ML1-only ZIP reader
    # exclusively in this disposable copy, never the actual tablet tools.
    script = recipe / "arch/test-rollback.sh"
    replace(script, "[[ $# == 3 ]] || exit 2", "[[ $# == 4 ]] || exit 2")
    replace(
        script,
        '    python3 -I -B "$vm/unpack.py" "$slot" | tee "$out/verified.txt"\n    slot=$work/lab/arch/slot',
        '    cp "$vm/ml2-modules" .\n    mkdir stage\n    cp -a "$vm/../../../pkg/lib" stage/',
    )
    return script


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument("fallback", type=Path, help="LPAT31 cloud tar.zst")
    parser.add_argument("output", type=Path, help="new directory for VM logs")
    parser.add_argument("--sha256", default=lab["PIN"], help="trusted GitHub artifact digest")
    args = parser.parse_args()
    need(os.geteuid() != 0 and args.sha256, "use a regular user and a trusted digest")
    need(not os.path.lexists(args.output) and args.output.parent.is_dir(), "need new results directory")
    expected = args.sha256.removeprefix("sha256:")
    with tempfile.TemporaryDirectory(prefix="ml2-systemd-") as folder:
        tmp = Path(folder)
        root = tmp / "lab"
        lab["unpack"](args.zip, expected, root)
        stage = lab["verify"](root, tmp)
        script = prepare(tmp / "recipe", stage)
        out = args.output
        subprocess.run(
            ["bash", script, root / "vm/slot", args.fallback, out, "--systemd"],
            check=True,
            stdin=subprocess.DEVNULL,
        )
        for name in ("tested.sha256", "images.sha256", "first.grubenv", "initial.env", "first.env"):
            need((out / name).read_bytes() == (root / "vm/rollback" / name).read_bytes(), name)
        (out / "source.sha256").write_text(expected + "  mipad2-7.4-ml2-binder-lab.zip\n")
        print("ML2_SYSTEMD_IPC_PASS (VM only)")


if __name__ == "__main__":
    main()
