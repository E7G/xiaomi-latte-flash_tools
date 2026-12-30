#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Test the actual early and post-switch-root scripts with no host sysfs mounted.
set -euo pipefail
export LC_ALL=C
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
runtime=$(realpath -e "${1:?linux_latte/fix_file/packages/mipad2-usb-serial/mipad2-usb-serial}")
printf '%s  %s\n' df2e9e916b7142a22139f7479d35c27327a3b9b4c44ed23a9f218755c38d93bc "$runtime" | sha256sum -c -
fixture=$(mktemp -d -t ml1-acm.XXXXXXXX)
trap 'rm -rf -- "$fixture"' EXIT
sys=$fixture/sys
dmi=$sys/class/dmi/id
parent=$sys/kernel/config/usb_gadget
g=$parent/mipad2
mkdir -p "$dmi" "$sys/class/udc/dwc3.0.auto" "$parent"
run() {
    bwrap --unshare-all --die-with-parent --clearenv --uid 0 --gid 0 \
        --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib /lib64 \
        --symlink usr/bin /bin --setenv PATH /usr/bin --dev /dev \
        --bind "$sys" /sys --ro-bind "$1" /helper -- /bin/sh /helper
}
early() { run "$here/mipad2-initrd-usb-serial"; }
echo 'Xiaomi Inc' > "$dmi/sys_vendor"
echo 'MI PAD 4' > "$dmi/product_name"
early | grep -F 'not a Mi Pad 2'
test ! -e "$g"
echo Mipad2 > "$dmi/product_name"
echo Other > "$dmi/sys_vendor"
early | grep -F 'not a Mi Pad 2'
test ! -e "$g"
echo 'Xiaomi Inc' > "$dmi/sys_vendor"
mkdir "$parent/other"
echo dwc3.0.auto > "$parent/other/UDC"
early
test ! -e "$g"
grep -Fxq dwc3.0.auto "$parent/other/UDC"
echo other-controller > "$parent/other/UDC"
early | grep -F 'early ACM bound'
test "$(cat "$g/UDC")" = dwc3.0.auto
test "$(cat "$g/functions/acm.usb0/console")" = 1
test "$(cat "$g/strings/0x409/product")" = 'Mi Pad 2 USB Serial'
test "$(readlink "$g/configs/c.1/acm.usb0")" = /sys/kernel/config/usb_gadget/mipad2/functions/acm.usb0
snapshot() {
    find "$parent" -type f -exec sha256sum {} + | sort
    find "$parent" -printf '%p %y %l %T@\n' | sort
}
before=$(snapshot)
early
run "$runtime" | grep -F 'preserving serial connection'
test "$before" = "$(snapshot)"
echo 'PASS: DMI, occupied UDC, ACM descriptors, idempotence and installed service handoff (fake sysfs)'
