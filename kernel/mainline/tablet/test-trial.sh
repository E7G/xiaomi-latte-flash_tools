#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Called only in test-stage.sh's private bubblewrap namespace.
set -euo pipefail
[[ $EUID == 0 && -f /disk && -f /lab.zip && -f /stable && -L /dev/mmcblk0p2 ]]
[[ $(readlink /dev/mmcblk0p2) == /tmp/ml1-disk.* && ! -e /sys/block ]]
boot=$1
base=/var/lib/mipad2-kernel
slot=$base/7.4.0-mipad2-ml1
g=/boot/grub
helper=/usr/local/libexec/mipad2-ml1-console-return
unit=/etc/systemd/system/mipad2-ml1-console-return
receipt=$(sha256sum < "$slot/receipt.json" | cut -d' ' -f1)
before=$(sha256sum "$g"/*)
args=(--boot "$boot" --receipt "$receipt" --run "$2" --archive "$3")
trial() { python3 -I -B /mainline/tablet/trial.py "${args[@]}" "$@"; }
refuse() {
    local why=$1
    shift
    if trial "$@" >/tmp/refusal 2>&1; then echo "Unexpected success: $why"; exit 1; fi
    grep -Fq "$why" /tmp/refusal || { cat /tmp/refusal; exit 2; }
    echo "PASS: refused $why"
}
# Production pins must reject the fixture. Change only the pins in a
# disposable test copy; never offer a runtime override for physical use.
refuse 'unrecognized LPAT31 baseline' --arm-once
mkdir /private
cp -R /mainline /private/
chmod -R go-w /private
python3 -I -B - "$slot" <<'PY'
from pathlib import Path
import json, sys, runpy
p = Path("/private/mainline/tablet/trial.py")
s = p.read_text()
baseline = json.loads((Path(sys.argv[1]) / "receipt.json").read_text())["baseline"]
for path, old in runpy.run_path(str(p))["ORIGINAL"].items():
    assert s.count(old) == 1
    s = s.replace(old, baseline[str(path)])
p.write_text(s)
PY
trial() { python3 -I -B /private/mainline/tablet/trial.py "${args[@]}" "$@"; }
trial --status | grep 'ML1_SELECTION=clean'
refuse 'receipt differs from original host record' --arm-once --receipt "$(printf '%064d' 0)"
mkdir "$unit.timer.d"
refuse 'systemd override' --arm-once
rmdir "$unit.timer.d"
mkdir /etc/systemd/system/mipad2-ml1-.service.d
refuse 'systemd override' --arm-once
rmdir /etc/systemd/system/mipad2-ml1-.service.d
mkdir -p /run/systemd/system
ln -s /dev/null "/run/systemd/system/${unit##*/}.timer"
refuse 'existing unit' --arm-once
unlink "/run/systemd/system/${unit##*/}.timer"
touch /run/foreground
refuse 'foreground application' --arm-once
unlink /run/foreground
touch /run/corrupt
refuse 'grub-fstest' --arm-once
unlink /run/corrupt
trial --verify |grep ML1_CONSOLE_PREPARED_NOT_ARMED
test "$(sha256sum "$g"/*)" = "$before"
test ! -e "$helper" && test ! -e "$unit.timer" && test ! -e "$unit.service"
trial --arm-once
trial --status |grep 'ML1_SELECTION=armed'
grub-editenv "$g/grubenv" list |grep -Fx 'next_entry=mipad2-740-ml1-once'
grep -Fq "systemd.wants=mipad2-ml1-console-return.timer ml1.trial=$boot" "$g/custom.cfg"
grep -Fq "ConditionKernelCommandLine=ml1.trial=$boot" "$unit.timer"
grep -Fxq 'SuccessAction=reboot' "$unit.service"
grep -Fq 'BOOT_IMAGE=(hd0,gpt2)/@/var/lib/mipad2-kernel/7.4.0-mipad2-ml1/vmlinuz' "$helper"
bash -n "$helper"
refuse 'not a fresh staged boot' --arm-once
cp "$unit.timer" /tmp/timer
echo foreign >> "$unit.timer"
refuse 'foreign return file' --withdraw
cp /tmp/timer "$unit.timer"
cp "$g/grubenv" /tmp/armed
grub-editenv "$g/grubenv" set next_entry=foreign
refuse 'unrecognized GRUB state' --withdraw
cp /tmp/armed "$g/grubenv"
cp "$g/custom.cfg" /tmp/combined
echo other >> "$g/custom.cfg"
refuse 'unrecognized GRUB state' --withdraw
cp /tmp/combined "$g/custom.cfg"
trial --withdraw
test "$(sha256sum "$g"/*)" = "$before"
test ! -e "$helper" && test ! -e "$unit.timer" && test ! -e "$unit.service"
cp /tmp/timer "$unit.timer"
trial --status |grep 'ML1_SELECTION=partial'
trial --withdraw
cp /tmp/combined "$g/custom.cfg"
trial --status |grep 'ML1_SELECTION=menu-only'
trial --withdraw
test "$(sha256sum "$g"/*)" = "$before"
refuse 'nothing to withdraw' --withdraw
echo 'PASS: checked arm, cancellation, interrupted publication, consumed selection, and exact LPAT31 restoration'
