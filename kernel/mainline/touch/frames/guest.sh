#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
export PATH=/bin
[ "$$" = 1 ] && [ -f /latte-touch-guest ] || exit 2
trap 'echo FRAME_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
[ "$(cat /sys/class/dmi/id/board_name)" = LATTE-I2C-QEMU ]
[ "$(cat /sys/class/dmi/id/bios_vendor)" = LATTE-I2C-TEST ]
mode=$(cat /mode)
params=/sys/module/latte_mock/parameters
$bb insmod /latte-mock.ko
case $mode in
    stock|fixed) /bin/sh /try.sh /latte-touch.ko ;;
    model|vendor)
        /reader reject
        $bb insmod /control/latte-touch.ko
        ;;
    *) exit 2 ;;
esac
dev=
for attempt in 1 2 3 4 5; do
    $bb sleep 1
    for ev in /sys/class/input/event*; do
        [ "$(cat "$ev/device/name")" = 'hid-over-i2c 2808:509C' ] || continue
        [ "$(cat "$ev/device/properties")" = 2 ] || continue
        dev=/dev/input/${ev##*/}
    done
    [ -z "$dev" ] || break
done
[ -c "$dev" ]
[ -L /sys/bus/hid/drivers/hid-multitouch/0018:2808:509C.* ]
echo "FRAME_CASE=$mode"
/reader "$dev"
for length in 11 1; do
    echo "$length" > "$params/frame_bytes"
    echo "FRAME_SIZE=$length"
    if [ "$length" = 11 ]; then
        echo 1 > "$params/alternate"
        next=alternate
    else
        echo 0 > "$params/alternate"
        next=
    fi
    if [ "$mode" = fixed ]; then
        /reader "$dev" $next
    else
        /reader "$dev" filtered
        echo 10 > "$params/frame_bytes"
        /reader "$dev" $next
    fi
done
echo 10 > "$params/frame_bytes"
echo 1 > "$params/alternate"
/reader "$dev" alternate
$bb rmmod latte_touch
[ ! -e /sys/bus/i2c/devices/i2c-FTSC1000 ]
$bb rmmod latte_mock
echo "FRAME_PASS=$mode"
trap - EXIT
$bb poweroff -f
