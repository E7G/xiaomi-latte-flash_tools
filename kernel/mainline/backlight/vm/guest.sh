#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
export PATH=/bin LD_LIBRARY_PATH=/lib
[ "$$" = 1 ] && [ -f /latte-panel-guest ] || exit 2
trap 'echo PANEL_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
mode=$(cat /mode)
board=PANEL
if [ "$mode" = joint ]; then board=I2C; fi
[ "$(cat /sys/class/dmi/id/board_name)" = "LATTE-$board-QEMU" ]
if [ "$(uname -r)" = 7.3.11-arch1-2 ]; then
    /bin/insmod /lp855x_bl.ko.zst
fi
[ -d /sys/bus/i2c/drivers/lp855x ]
$bb insmod /latte-panel.ko
[ -L /sys/bus/platform/drivers/latte-panel/LATX0003:00 ]
p=/sys/module/latte_panel/parameters
bd=/sys/class/backlight/latte-bl02
readval() { cat "$p/$1"; }
if [ "$mode" = native ]; then
    [ -L /sys/class/backlight/lcd-backlight ]
    [ "$(readval configs)" = 1 ]
    before=$(readval writes)
    /bin/sh /try.sh /latte-bl.ko
    [ ! -e /sys/module/latte_bl ]
    [ "$(readval writes)" = "$before" ]
    echo PANEL_NATIVE=lp855x-untouched
    $bb rmmod latte_panel
    echo "PANEL_PASS=$mode"
    trap - EXIT
    $bb poweroff -f
fi
[ "$(readval reads),$(readval writes)" = 0,0 ]
rc=0
/bin/sh /check.sh || rc=$?
echo "PANEL_CHECK=$mode,$rc"
case "$mode" in
    joint|visible|address|pwm|off|disabled|read-error)
        [ "$rc" = 2 ]
        [ -L /sys/bus/i2c/devices/i2c-LP855600:01 ]
        [ ! -L /sys/bus/i2c/devices/i2c-LP855600:01/driver ] ;;
    *) [ "$rc" = 1 ] ;;
esac
[ "$(readval reads),$(readval writes)" = 0,0 ]
case "$mode" in
    joint)
        [ -f /latte-touch-guest ]
        $bb insmod /latte-mock.ko
        /bin/sh /touch/try.sh /latte-touch.ko
        /bin/sh /try.sh /latte-bl.ko
        touch_event=
        for ev in /sys/class/input/event*; do
            if [ "$(cat "$ev/device/name")" = 'hid-over-i2c 2808:509C' ]; then
                touch_event=/dev/input/${ev##*/}
            fi
        done
        [ -n "$touch_event" ]
        echo 96 > "$bd/brightness"
        /reader "$touch_event"
        [ "$(readval level),$(readval writes)" = 96,1 ]
        /bin/rmmod latte_bl
        [ "$(readval level),$(readval writes)" = 77,2 ]
        echo 1 > /sys/module/latte_mock/parameters/alternate
        /reader "$touch_event" alternate
        /bin/rmmod latte_touch
        [ ! -e /sys/bus/i2c/devices/i2c-FTSC1000 ]
        $bb rmmod latte_mock
        echo PANEL_JOINT=touch-during-and-after-restore ;;
    visible)
        /bin/sh /try.sh /latte-bl.ko
        [ "$(readval writes)" = 0 ]
        [ "$(cat "$bd/type")" = platform ]
        [ "$(cat "$bd/max_brightness")" = 255 ]
        [ "$(cat "$bd/brightness")" = 77 ]
        [ "$(cat "$bd/actual_brightness")" = 77 ]
        before=$(readval reads)
        /bin/sh /try.sh /latte-bl.ko
        [ "$before" = "$(readval reads)" ]
        for fault in 1 2 3; do
            echo "$fault" > "$p/fault"
            if echo 120 > "$bd/brightness"; then exit 1; fi
            [ "$(cat "$bd/brightness"),$(readval level),$(readval writes)" = 77,77,0 ]
        done
        echo 0 > "$p/fault"
        echo PANEL_FAULTS=brightness-read,control-read,write
        echo 125 > "$bd/brightness"
        [ "$(cat "$bd/actual_brightness"),$(readval level)" = 125,125 ]
        if echo 256 > "$bd/brightness"; then exit 1; fi
        if echo 0 > "$bd/brightness"; then exit 1; fi
        [ "$(readval writes),$(readval level)" = 1,125 ]
        [ "$(cat "$bd/brightness")" = 125 ]
        echo 130 > "$p/control"
        if echo 98 > "$bd/brightness"; then exit 1; fi
        [ "$(readval writes)" = 1 ]
        echo 131 > "$p/control"
        /bin/rmmod latte_bl
        [ ! -e "$bd" ]
        [ "$(readval writes),$(readval level)" = 2,77 ]
        echo PANEL_IO=77,125,restore-77
        /bin/sh /try.sh /latte-bl.ko
        echo 111 > "$bd/brightness"
        echo 130 > "$p/control"
        /bin/rmmod latte_bl
        [ "$(readval writes),$(readval level)" = 3,111 ]
        echo 131 > "$p/control"
        /bin/sh /try.sh /latte-bl.ko
        echo 100 > "$bd/brightness"
        echo 31 > "$p/level"
        [ "$(cat "$bd/actual_brightness")" = 31 ]
        if echo 88 > "$bd/brightness"; then exit 1; fi
        /bin/rmmod latte_bl
        [ "$(readval writes),$(readval level)" = 4,31 ]
        echo PANEL_RESTORE=external-change-preserved
        /bin/sh /try.sh /latte-bl.ko
        echo LATX0003:00 > /sys/bus/platform/drivers/latte-panel/unbind
        [ ! -e "$bd" ]
        /bin/rmmod latte_bl
        echo PANEL_UNBIND=clean ;;
    *)
        case "$mode" in
            read-error) echo 2 > "$p/fault" ;;
            disabled) echo 130 > "$p/control" ;;
            pwm) echo 1 > "$p/control" ;;
            off) echo 0 > "$p/level" ;;
        esac
        if /bin/sh /try.sh /latte-bl.ko; then exit 1; fi
        [ ! -e /sys/module/latte_bl ]
        if /bin/insmod /latte-bl.ko; then
            [ ! -e "$bd" ]
            /bin/rmmod latte_bl
        fi
        [ ! -e "$bd" ]
        case "$mode" in
            pwm|off|disabled|read-error) [ "$(readval reads)" -gt 0 ] ;;
            *) [ "$(readval reads)" = 0 ] ;;
        esac
        [ "$(readval writes)" = 0 ]
        echo PANEL_DENIED=no-writes ;;
esac
[ "$(readval invalid),$(readval configs)" = 0,0 ]
$bb rmmod latte_panel
echo "PANEL_PASS=$mode"
trap - EXIT
$bb poweroff -f
