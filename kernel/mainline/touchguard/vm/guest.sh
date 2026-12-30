#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] || exit 2
trap 'echo TEST_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-GAUGE-QEMU ]
$bb insmod /led-class.ko
$bb insmod /enum.ko
read -r kind mode </case
case "$kind:$mode" in
    base:hidden|base:atmel|tg2:hidden|tg2:atmel|tg2:busy4a|tg2:busy4b|tg2:missing|tg2:focal) ;;
    *) exit 2 ;;
esac
case "$mode" in
    busy4a|busy4b) $bb insmod /latte-mock.ko "alternate_addr=0x${mode#busy}" ;;
    *) $bb insmod /latte-mock.ko ;;
esac
bus=/sys/bus/i2c/devices
ct=$bus/i2c-FTSC1000
p=/sys/module/latte_mock/parameters
led=/sys/class/leds/mipad2:white:touch-buttons-backlight
for cycle in 1 2; do
    if [ "$mode" = atmel ]; then [ -L "$bus/i2c-ATML1000:00" ];fi
    $bb insmod /x86-android-tablets.ko
    for name in ktd2026 tfa9890:00 tfa9890:01; do [ -L "$bus/i2c-$name" ]; done
    [ -d "$led" ]
    echo "BOARD_CHILDREN=$cycle,tfa=2,ktd=1,led=1"
    if [ "$kind" = base ]; then
        [ -e "$ct" ] && [ ! -L "$ct/driver" ] || exit 1
        [ "$($bb cat "$ct/waiting_for_supplier")" = 1 ]
        [ "$($bb cat "$p/requests")" = "$cycle" ]
        [ "$($bb cat "$p/transfers")" = 0 ]
        echo BOARD_WAITING=1
    elif [ "$mode" = hidden ]; then
        [ -L "$ct/driver" ]
        ev=
        for dev in /sys/class/input/event*; do
            if [ "$($bb cat "$dev/device/name")" = 'hid-over-i2c 2808:509C' ]; then
                [ -z "$ev" ]
                ev=/dev/input/${dev##*/}
            fi
        done
        [ -n "$ev" ]
        /reader "$ev"
        /keys
        [ "$($bb cat "$p/requests")" = "$((cycle * 2))" ]
        echo BOARD_INPUT=touch,keys
    else
        [ ! -e "$ct" ]
        [ "$($bb cat "$p/requests")" = 0 ]
        [ "$($bb cat "$p/transfers")" = 0 ]
        echo BOARD_SHARED=gpio:0,i2c:0
    fi
    $bb rmmod x86_android_tablets
    for name in FTSC1000 ktd2026 tfa9890:00 tfa9890:01; do [ ! -e "$bus/i2c-$name" ]; done
    [ ! -e "$led" ]
    [ ! -e /sys/bus/hid/devices/0018:2808:509C.* ]
    if [ "$mode" = atmel ]; then [ -L "$bus/i2c-ATML1000:00" ];fi
    echo "BOARD_CLEANUP=$cycle"
done
$bb rmmod latte_mock
$bb rmmod enum
echo "BOARD_PASS=$kind,$mode"
trap - EXIT
$bb poweroff -f
