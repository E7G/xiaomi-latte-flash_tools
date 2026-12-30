#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
export PATH=/usr/bin:/bin LD_LIBRARY_PATH=/lib:/usr/lib
[ "$$" = 1 ] && [ -f /latte-touch-guest ] || exit 2
trap 'echo "NAV_I2C_FAIL=$?"; $bb tail /tmp/daemon || :; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
test -d /sys/firmware/efi
[ "$(cat /sys/class/dmi/id/board_name)" = LATTE-I2C-QEMU ]
echo "NAV_I2C_RELEASE=$(uname -r)"
$bb insmod /latte-mock.ko
/bin/sh /try.sh /latte-touch.ko
lookup() {
    touch=
    keys=
    for d in /sys/class/input/event*; do
        case "$(cat "$d/device/name")" in
            'hid-over-i2c 2808:509C Keyboard') [ -z "$keys" ]; keys=$d ;;
            'hid-over-i2c 2808:509C') [ -z "$touch" ]; touch=$d ;;
        esac
    done
    [ -n "$touch" ] && [ -n "$keys" ] || exit 1
    parent=$(readlink -f "$touch/device/../..")
    [ "$parent" = "$(readlink -f "$keys/device/../..")" ]
    case "$parent" in */i2c-FTSC1000/0018:2808:509C.*) ;; *) exit 1 ;; esac
    [ "$(cat "$keys/device/phys")" = i2c-FTSC1000 ]
    echo NAV_I2C_SHARED_HID=1
}
lookup
echo NAV_I2C_STAGE=raw
/keys
/reader "/dev/input/${touch##*/}"
setup() { /bin/sh /source/navkeys.sh "$1"; }
setup check
setup install
setup install
SYSTEMD_LOG_LEVEL=debug /usr/lib/systemd/systemd-udevd --daemon >/tmp/daemon 2>&1
udevadm trigger --action=add --settle "$keys"
check() {
    udevadm info --query=property "$keys" >/tmp/props
    grep -Fx MIPAD2_NAVKEYS_74=1 /tmp/props
    if grep -q ^MIPAD2_NAVKEYS_72 /tmp/props;then exit 1;fi
    /keys
}
echo NAV_I2C_STAGE=mapped
check
echo 1 > /sys/module/latte_mock/parameters/alternate
/reader "/dev/input/${touch##*/}" alternate
drop() {
    /bin/rmmod latte_touch
    udevadm settle --timeout=8
    [ ! -e /sys/bus/i2c/devices/i2c-FTSC1000 ]
    [ ! -e "$touch" ]
    [ ! -e "$keys" ]
}
drop
/bin/sh /try.sh /latte-touch.ko
udevadm settle --timeout=8
lookup
echo NAV_I2C_STAGE=reloaded
check
echo 0 > /sys/module/latte_mock/parameters/alternate
/reader "/dev/input/${touch##*/}"
drop
setup remove
udevadm control --reload
/bin/sh /try.sh /latte-touch.ko
udevadm settle --timeout=8
lookup
echo NAV_I2C_STAGE=removed
udevadm info --query=property "$keys" >/tmp/props
if grep -Eq '^(KEYBOARD_KEY_|MIPAD2_NAVKEYS_)' /tmp/props; then exit 1; fi
/keys
/reader "/dev/input/${touch##*/}"
drop
$bb rmmod latte_mock
echo NAV_I2C_PASS
trap - EXIT
$bb poweroff -f
