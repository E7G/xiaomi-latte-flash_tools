#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -f /case ] || exit 1
trap 'echo GAUGE_FAIL; $bb poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
$bb mount -t devtmpfs devtmpfs /dev
[ -d /sys/firmware/efi ]
read -r mode < /case
param=/sys/module/gauge/parameters
check() {
    echo "$1" > "$param/flags"
    echo "$2" > "$param/milliamps"
    status=$($bb cat "$bat/status")
    current=$($bb cat "$bat/current_now")
    cap=$($bb cat "$bat/capacity")
    echo "GAUGE_READ=$1,$2,$status,$current,$cap"
    [ "$cap" = 100 ] && [ "$current" = "$(( $2 * 1000 ))" ] && [ "$status" = "$3" ] || exit 1
}
for variant in stock scoped integrated; do
    echo "GAUGE_DRIVER=$variant"
    $bb insmod "/$variant/bq27xxx_battery.ko"
    $bb insmod "/$variant/bq27xxx_battery_i2c.ko"
    for chip in bq27520 bq27510; do
        other=0
        if [ "$chip" = bq27510 ];then other=1;fi
        $bb insmod /gauge.ko other=$other
        bat=/sys/class/power_supply/$chip-0
        [ -d "$bat" ]
        [ "$($bb cat "$bat/type")" = Battery ]
        echo "GAUGE_CHIP=$chip"
        overlap=Full
        if [ "$variant" != stock ] && [ "$mode" = tablet ] && [ "$other" = 0 ];then overlap=Discharging;fi
        check 0x229 -836 "$overlap"
        check 0x228 -836 Full
        check 0x229 0 Full
        check 0x229 600 Full
        check 0x029 -836 Discharging
        check 0x028 0 "Not charging"
        check 0x028 600 Charging
        [ "$($bb cat "$param/rejected")" = 0 ]
        [ "$($bb cat "$param/reads")" -ge 28 ]
        $bb rmmod gauge
        [ ! -e "$bat" ]
        echo GAUGE_CLEAN
    done
    $bb rmmod bq27xxx_battery_i2c
    $bb rmmod bq27xxx_battery
done
echo "GAUGE_PASS=$mode"
trap - EXIT
$bb poweroff -f
