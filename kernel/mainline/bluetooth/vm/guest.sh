#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -f /uart-vm ] || exit 2
trap 'echo UART_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-UART-QEMU ]
read mode hid raw visible expected < /uart-vm
dev=/sys/bus/acpi/devices/$hid:00
[ "$($bb cat "$dev/status")" = "$raw" ]
[ "$($bb cat "$dev/hid")" = "$hid" ]
echo "UART_FIRMWARE=$hid,$raw"
$bb insmod /latte-uart.ko
[ -L /sys/bus/platform/drivers/latte-uart/LATX0002:00 ]
set -- /sys/bus/serial/devices/*-*
if [ "$visible" = 1 ]; then
    [ "$#" = 1 ]
    [ -L "$1" ]
    [ "$($bb readlink -f "$1/firmware_node")" = "$($bb readlink -f "$dev")" ]
    $bb grep -q "^MODALIAS=acpi:$hid:" "$1/uevent"
    echo "UART_CHILD=$hid"
else
    [ ! -e "$1" ]
    [ ! -e "$dev/physical_node" ]
    echo UART_CHILD=none
fi
export PATH=/bin
rc=0
/bin/busybox sh /check.sh || rc=$?
echo "CHECK_RESULT=$rc"
[ "$rc" = "$expected" ]
$bb rmmod latte_uart
set -- /sys/bus/serial/devices/*
[ ! -e "$1" ]
echo "UART_PASS=$mode"
trap - EXIT
$bb poweroff -f
