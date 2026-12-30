#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate an isolated, single-build ML2 console trial kit. No device operations."""

import argparse
import hashlib
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BASE = HERE.parent
RUN = "52667279543"
PIN = "e7fd4e4c252bceb7881e2d2bd9923ad4683d871cf7600fbc9ca0ca6d8770df0d"
ARMED = "4827dbafb99a63175310b60b082353f1d773d2218768b4ec2a8c102e190ca339"
INPUTS = "336c9911bcf1a9802b134c6ff605f0b81ce831c1ed62532f2c921e85225abec0"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def profile(name):
    return name.replace("ml1", "ml2").replace("ML1", "ML2")


def adapt(path, source):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(profile((BASE / source).read_text()))


def stage_tools(root, replace):
    # Reuse the exact generated recipe from the offline verifier rather than
    # requiring Rust, kernel sources, git or a writable source tree on the device.
    arch = root / "arch"
    for name in ("verify.py", "check-versions.py"):
        shutil.copyfile(HERE / name, arch / name)
    replace(
        arch / "verify.py",
        '    rec = tmp / "recipe"\n    run(sys.executable, "-I", "-B", HERE / "arch-lab.py", rec)',
        "    rec = HERE.parent",
    )
    adapt(root / "tools/preflight.sh", "tools/preflight.sh")
    replace(root / "tools/preflight.sh", 'for id in "$tid"', 'for id in "$tid" mipad2-740-ml1-once')
    adapt(root / "tablet/stage.py", "tablet/stage.py")
    p = root / "tablet/stage.py"
    replace(
        p,
        'ARCH / "verify-lab.py", ARCH / "verify-pair.py"',
        'ARCH / "verify.py", ARCH / "check-versions.py", ARCH / "verify-pair.py", TOOLS / "config.sh"',
    )
    replace(p, 'str(ARCH / "verify-lab.py")', 'str(ARCH / "verify.py")')
    replace(p, 'require = VERIFY["require"]', 'require = VERIFY["need"]')
    replace(
        p,
        """# Same signed kernel and modules. Both complete ZIPs were independently verified.
RUNS = {"52641390153": VERIFY["PIN"],
        "52643884653": "9882e9a15bd2baa9526e7dac0d7ae2fb19b30c556c49bfe1fed3079296e19069"}""",
        f'''RUNS = {{"{RUN}": "{PIN}"}}
require(VERIFY["PIN"] == RUNS["{RUN}"] and REL == "7.4.0-mipad2-ml2", "wrong verifier")''',
    )
    replace(
        p,
        """    art, = lab.glob("package.*/artifacts")
    archive = VERIFY["verify_evidence"](lab, art)
    stage = tmp / "verified"
    VERIFY["verify_modules"](art, archive, stage)""",
        """    art = lab / "artifacts"
    stage = VERIFY["verify"](lab, tmp)""",
    )
    replace(p, 'lab / "arch/slot"', 'lab / "vm/slot"')
    replace(
        p,
        "private.write(upload.read(info.st_size))",
        """remaining = info.st_size
        while remaining:
            chunk = upload.read(min(1 << 20, remaining))
            require(chunk, "truncated upload")
            private.write(chunk)
            remaining -= len(chunk)
        require(not upload.read(1), "upload grew")""",
    )
    replace(
        p,
        "argparse.ArgumentParser(description=__doc__)",
        "argparse.ArgumentParser(description=__doc__, allow_abbrev=False)",
    )
    replace(p, "and sys.flags.isolated,", "and sys.flags.isolated and sys.dont_write_bytecode,")
    replace(
        p,
        '    for tree in (ROOT, ARCH, ROOT / "tablet", TOOLS):',
        """    for tree in (ROOT, ARCH, ROOT / "tablet", TOOLS, ROOT / "tests"):""",
    )
    replace(
        p,
        '    for path in (ROOT / "tablet/stage.py",',
        """    for path in (ROOT / "SHA256SUMS", ROOT / "patched.sha256", ROOT / "tests/list",
                 ARCH / "mipad2-initrd-usb-serial", ARCH / "mipad2-initrd-usb-serial.service",
                 ROOT / "tablet/stage.py",""",
    )
    # Don't publish a slot when the original LPAT31 baseline won't be
    # eligible for a reversible trial. Inspection must not need write access.
    replace(
        p,
        "        state = snapshot()",
        """        state = snapshot()
        if args.stage_only:
            baseline = runpy.run_path(str(ROOT / "tablet/trial.py"))["ORIGINAL"]
            require(all(state[str(path)] == h for path, h in baseline.items()), "unrecognized LPAT31 baseline")
            require(shutil.disk_usage("/").free > 576 << 20, "need 576 MiB free before staging")""",
    )
    replace(
        p,
        'ROOT / "tablet/stage.py", ARCH / "verify.py",',
        'ROOT / "tablet/stage.py", ROOT / "tablet/trial.py", ARCH / "verify.py",',
    )
    # Account for the duplicate bounded ZIP copy and newc verification scratch.
    replace(p, "free > 192 << 20", "free > 256 << 20")
    for name in (
        "mipad2-ml1-console-return",
        "mipad2-ml1-console-return.timer",
        "mipad2-ml1-console-return.service",
    ):
        adapt(root / "tablet/console" / profile(name), "tablet/console/" + name)
    p = root / "tablet/trial.py"
    adapt(p, "tablet/trial.py")
    replace(p, 'regular(HERE.parent / "arch/verify-lab.py")', 'regular(HERE.parent / "arch/verify.py")')
    replace(p, "41276d1d383c27048bb6f9bbf5e5f10587c9ec106b25fbb6ec7aa078d050d902", ARMED)
    replace(p, "free > 192 << 20", "free > 256 << 20")
    replace(p, "with 192 MiB free", "with 256 MiB free")
    # Publish the one-shot last. A normal error after the rename must not
    # strand an armed trial when control has returned to the operator.
    replace(
        p,
        """    replace(ENV, old, new)
    state[str(ENV)] = ARMED
    stage["fresh"](args.boot, state)
    check(status(base, full, files) == "armed", "one-shot selection failed")""",
        """    try:
        replace(ENV, old, new)
        state[str(ENV)] = ARMED
        stage["fresh"](args.boot, state)
        check(status(base, full, files) == "armed", "one-shot selection failed")
    except (ValueError, OSError, subprocess.SubprocessError):
        if status(base, full, files) == "armed":
            withdraw(base, full, files)
            print("ML2_ARM_FAILED_WITHDRAWN", file=sys.stderr)
        raise""",
    )
    replace(
        p,
        '    original = report["boot"]',
        f'''    check(report["run"] == "{RUN}" and report["archive_sha256"] == "{PIN}"
          and report["hardware_boot_verified"] is False, "wrong ML2 archive receipt")
    original = report["boot"]''',
    )


def test_tools(root, replace):
    # Never put the namespace fixture or baseline substitution on a tablet.
    p = root / "tablet/test-stage.sh"
    shutil.copyfile(BASE / "arch/test-handoff.sh", root / "arch/test-handoff.sh")
    adapt(p, "tablet/test-stage.sh")
    adapt(root / "tablet/test-trial.sh", "tablet/test-trial.sh")
    replace(
        p,
        """    6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c) run=52641390153 ;;
    9882e9a15bd2baa9526e7dac0d7ae2fb19b30c556c49bfe1fed3079296e19069) run=52643884653 ;;""",
        f"    {PIN}) run={RUN} ;;",
    )
    replace(
        p,
        "{tools,arch,tablet,SHA256SUMS,patched.sha256}",
        "{tools,arch,tablet,tests,SHA256SUMS,patched.sha256}",
    )
    replace(p, "wrong ZIP SHA-256", "wrong ZIP digest")
    # Validate the production gate before creating a private fixture. Keep
    # the original copy for test-trial.sh to prove that arming is also refused.
    replace(
        p,
        "archive=/tmp/wrong.zip",
        """reject 'unrecognized LPAT31 baseline'
mkdir /fixture
cp -R /mainline /fixture/
chmod -R go-w /fixture
python3 -I -B - <<'FIXTURE'
from pathlib import Path
import hashlib, runpy
p = Path("/fixture/mainline/tablet/trial.py")
s = p.read_text()
for path, old in runpy.run_path(str(p))["ORIGINAL"].items():
    assert s.count(old) == 1
    s = s.replace(old, hashlib.sha256(path.read_bytes()).hexdigest())
p.write_text(s)
FIXTURE
trial() { python3 -I -B /fixture/mainline/tablet/stage.py --stage-only --boot "$boot" --run "$RUN_ID" "$archive"; }
archive=/tmp/wrong.zip""",
    )
    replace(
        p,
        "  'uname:-r') echo 7.2.15-mipad2-integrated-lpat31 ;;",
        """  'uname:-r')
    if [[ -e /run/late-disconnect ]] && grep -aq 'next_entry=mipad2-740-ml2-once' /boot/grub/grubenv; then
        echo disconnected > /sys/class/udc/dwc3.0.auto/state
    fi
    echo 7.2.15-mipad2-integrated-lpat31 ;;""",
    )
    replace(
        root / "tablet/test-trial.sh",
        "trial --arm-once\ntrial --status",
        """touch /run/late-disconnect
refuse 'changed: udc/dwc3.0.auto/state' --arm-once
grep -Fxq ML2_ARM_FAILED_WITHDRAWN /tmp/refusal
test "$(sha256sum "$g"/*)" = "$before"
test ! -e "$helper" && test ! -e "$unit.timer" && test ! -e "$unit.service"
echo 'PASS: disconnect after selection automatically withdrew the trial'
unlink /run/late-disconnect
echo configured > /sys/class/udc/dwc3.0.auto/state
trial --arm-once
trial --status""",
    )
    replace(
        p,
        "oldboot=$boot",
        """echo 'menuentry "other" --id mipad2-740-ml1-once { true; }' >> "$g/custom.cfg"
before=$(baseline)
reject 'Another or retained trial'
sed -i '$d' "$g/custom.cfg"
before=$before_conflict
test "$(baseline)" = "$before"
oldboot=$boot""",
    )
    replace(
        p,
        "archive=/tmp/wrong.zip",
        """original_run=$RUN_ID
RUN_ID=52643884653
reject 'invalid choice'
RUN_ID=$original_run
archive=/tmp/wrong.zip""",
    )
    replace(
        p,
        'assert report["run"] == sys.argv[3]',
        f'''assert report["archive_sha256"] == "{PIN}" and report["release"] == "7.4.0-mipad2-ml2"
assert report["run"] == sys.argv[3]''',
    )


def generate(output, tests):
    pins = HERE / "tablet.sha256"
    if sha(pins) != INPUTS:
        raise SystemExit("Review the changed tablet input set first")
    subprocess.run(["sha256sum", "-c", "--strict", "--quiet", pins], cwd=BASE, check=True)
    replace = runpy.run_path(str(HERE / "recipe.py"))["replace"]
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        rec = work / "recipe"
        subprocess.run([sys.executable, "-I", "-B", HERE / "arch-lab.py", rec], check=True)
        root = work / "kit"
        for name in (
            "SHA256SUMS",
            "patched.sha256",
            "tools/menu.py",
            "tools/config.sh",
            "tools/modules.py",
            "arch/test-pci.py",
            "arch/pci-aliases.txt",
            "arch/verify-pair.py",
            "arch/mipad2-initrd-usb-serial",
            "arch/mipad2-initrd-usb-serial.service",
            "tests/list",
        ):
            (root / name).parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(rec / name, root / name)
        stage_tools(root, replace)
        if tests:
            shutil.copyfile(rec / "arch/test-rollback.sh", root / "arch/test-rollback.sh")
            test_tools(root, replace)
        files = sorted(p for p in root.rglob("*") if p.is_file())
        for path in files:
            if path.suffix == ".py":
                compile(path.read_bytes(), str(path), "exec")
            if path.suffix == ".sh":
                subprocess.run(["bash", "-n", path], check=True)
        manifest = root / "KIT.sha256"
        manifest.write_text("".join(f"{sha(p)}  {p.relative_to(root)}\n" for p in files))
        subprocess.run(["mv", "-T", "--no-clobber", "--", root, output], check=True)
        if root.exists():
            raise SystemExit("Destination already exists")
    print("ML2_KIT_SHA256=" + sha(output / "KIT.sha256"))


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("output", type=Path, help="new output directory")
    parser.add_argument(
        "--with-tests", action="store_true", help="bubblewrap regression only; never deploy this copy"
    )
    args = parser.parse_args()
    if os.geteuid() == 0 or os.path.lexists(args.output) or not args.output.parent.is_dir():
        parser.error("use an ordinary Linux user and a new directory")
    generate(args.output, args.with_tests)


if __name__ == "__main__":
    main()
