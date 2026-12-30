#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -r /case ] || exit 1
trap 'echo ENUM_FAIL; $bb poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
$bb mount -t devtmpfs devtmpfs /dev
[ -d /sys/firmware/efi ]
read -r kind mode < /case
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-GAUGE-QEMU ]
[ ! -f /led-class.ko ] || $bb insmod /led-class.ko
$bb insmod /enum.ko
$bb insmod /bq27xxx_battery.ko
$bb insmod /bq27xxx_battery_i2c.ko
bus=/sys/bus/i2c/devices
bat=/sys/class/power_supply/bq27520-0
led=/sys/class/leds/mipad2:white:touch-buttons-backlight
hid=TXN27520
[ "$mode" != cid ] || hid=LATX0004
adev=/sys/bus/acpi/devices/$hid:00
ac=$bus/i2c-$hid:00
status=15
[ "$mode" != hidden ] || status=0
[ "$($bb cat "$adev/status")" = "$status" ]
[ ! -d "$bat" ]
expected=Full
[ "$kind" != combined ] || expected=Discharging
case "$kind:$mode" in
    *:hidden|fixed:visible|combined:visible)
        [ ! -d "$ac" ]
        for cycle in 1 2; do
            $bb insmod /x86-android-tablets.ko
            [ -d "$bus/i2c-ktd2026" ]
            [ -d "$led" ]
            [ -d "$bus/i2c-bq27520" ]
            [ "$($bb readlink -f "$bat/device")" = "$($bb readlink -f "$bus/i2c-bq27520")" ]
            [ "$($bb cat "$bat/status")" = "$expected" ]
            [ "$($bb cat "$bat/capacity")" = 100 ]
            [ "$($bb cat "$bat/current_now")" = -836000 ]
            [ "$($bb cat /sys/module/enum/parameters/rejected)" = 0 ]
            echo "ENUM_BOARD=$kind,$mode,$cycle,$expected,-836000,100,led,ktd2026"
            $bb rmmod x86_android_tablets
            for dev in "$ac" "$bus/i2c-bq27520" "$bus/i2c-ktd2026" "$led" "$bat"; do
                [ ! -e "$dev" ]
            done
        done ;;
    *)
        [ -d "$ac" ]
        [ ! -e "$ac/driver" ]
        [ "$($bb readlink -f "$ac/firmware_node")" = "$($bb readlink -f "$adev")" ]
        if [ "$mode" = visible ]; then
            if $bb insmod /x86-android-tablets.ko; then exit 1; fi
            [ ! -d "$led" ]
            [ ! -d "$bus/i2c-ktd2026" ]
            [ -d "$ac" ]
            [ ! -d "$bat" ]
        fi
        echo "ENUM_ACPI=$kind,$mode,$hid" ;;
esac
$bb rmmod bq27xxx_battery_i2c
$bb rmmod bq27xxx_battery
$bb rmmod enum
[ ! -e "$ac" ]
[ ! -e "$bus/i2c-bq27520" ]
echo "ENUM_PASS=$kind,$mode"
trap - EXIT
$bb poweroff -f
