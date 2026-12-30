#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
export PATH=/bin LD_LIBRARY_PATH=/lib
[ "$$" = 1 ] && [ -f /latte-touch-guest ] || exit 2
trap 'echo TOUCH_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
mode=$($bb cat /mode)
client=/sys/bus/i2c/devices/i2c-FTSC1000
params=/sys/module/latte_mock/parameters
controller=/sys/bus/platform/drivers/latte-mock
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-I2C-QEMU ]
case "$mode" in
    occupied|conflict|noreset) $bb insmod /latte-mock.ko "$mode=1" ;;
    busy4a|busy4b) $bb insmod /latte-mock.ko "alternate_addr=0x${mode#busy}" ;;
    *) $bb insmod /latte-mock.ko ;;
esac
[ -L "$controller/LATX0001:00" ]
[ ! -e "$client" ]
case "$mode" in
    atmel)
        [ "$($bb cat /sys/bus/acpi/devices/ATML1000:00/status)" = 15 ]
        [ -L /sys/bus/i2c/devices/i2c-ATML1000:00 ] ;;
    alternate-focal)
        [ "$($bb cat /sys/bus/acpi/devices/FTSC0001:00/status)" = 15 ]
        [ ! -e /sys/bus/i2c/devices/i2c-FTSC0001:00 ] ;;
    busy4a|busy4b)
        [ "$($bb cat /sys/bus/i2c/devices/*-00${mode#busy}/name)" = dummy ] ;;
esac
rc=0
/bin/sh /check.sh || rc=$?
case "$mode" in
    hidden|conflict|noreset) [ "$rc" = 2 ] ;;
    *) [ "$rc" = 1 ] ;;
esac
echo "TOUCH_CHECK=$mode,$rc"
check_input() {
    /bin/sh /try.sh /latte-touch.ko
    for n in 1 2 3 4 5; do
        $bb sleep 1
        for ev in /sys/class/input/event*; do
            if [ "$($bb cat "$ev/device/name")" = 'hid-over-i2c 2808:509C' ]; then
                [ -L "$client/driver" ]
                [ -L /sys/bus/hid/drivers/hid-multitouch/0018:2808:509C.* ]
                /bin/sh /check.sh
                /reader "/dev/input/${ev##*/}"
                return 0
            fi
        done
    done
    return 1
}
case "$mode" in
    hidden)
        if [ "$($bb uname -r)" = 7.3.11-arch1-2 ]; then
            [ ! -e /sys/module/i2c_hid_of ]
            [ ! -e /sys/module/hid_multitouch ]
        fi
        check_input
        if [ "$($bb uname -r)" = 7.3.11-arch1-2 ]; then
            [ -e /sys/module/i2c_hid_of ]
            [ -e /sys/module/hid_multitouch ]
            echo 'ARCH_MODULES=loaded'
        fi
        /bin/sh /try.sh /latte-touch.ko
        $bb rmmod latte_touch
        [ ! -e "$client" ]
        [ ! -e /sys/bus/hid/devices/0018:2808:509C.* ]
        check_input
        [ "$($bb cat "$params/requests")" = 4 ]
        echo LATX0001:00 > "$controller/unbind"
        [ ! -e "$client" ]
        [ ! -e /sys/bus/hid/devices/0018:2808:509C.* ]
        $bb rmmod latte_touch
        echo 'TOUCH_CLEANUP=unload,reload,controller-unbind'
        ;;
    noreset)
        if /bin/sh /try.sh /latte-touch.ko; then exit 1; fi
        [ ! -e /sys/module/latte_touch ]
        [ ! -e "$client" ]
        [ "$($bb cat "$params/requests")" = 1 ]
        [ "$($bb cat "$params/transfers")" = 0 ]
        echo 'TOUCH_ROLLBACK=noreset,gpio=1,i2c=0'
        ;;
    *)
        /reader reject
        [ ! -e /sys/module/latte_touch ]
        [ ! -e "$client" ]
        if [ "$mode" = occupied ]; then
            [ "$($bb cat /sys/bus/i2c/devices/*-0038/name)" = dummy ]
        fi
        requests=$($bb cat "$params/requests")
        if [ "$mode" = conflict ]; then [ "$requests" = 1 ]; else [ "$requests" = 0 ]; fi
        [ "$($bb cat "$params/transfers")" = 0 ]
        echo "TOUCH_REJECT=$mode,gpio=$requests,i2c=0"
        ;;
esac
$bb rmmod latte_mock
echo "TOUCH_PASS=$mode"
trap - EXIT
$bb poweroff -f
