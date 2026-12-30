#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -f /latte-fw-guest ] || exit 1
trap 'echo RADIO_FAIL; $bb poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-FW-QEMU ]
[ "$($bb cat /sys/class/dmi/id/bios_vendor)" = LATTE-FW-TEST ]
echo "RADIO_KERNEL=$($bb uname -r)"
load() {
    $bb insmod /board-fw.ko missing="$1"
    $bb rmmod board_fw
}
# No Cypress targets, no HCD: the compressed board calibration still works.
load 11
$bb mv /cypress /lib/firmware/cypress
load 8
$bb mv /radio/BCM4356A2.hcd /lib/firmware/brcm/
load 0
$bb mkdir -p /lib/firmware/updates/brcm
# A different uncompressed calibration would shadow the compressed one.
echo bad > '/lib/firmware/updates/brcm/brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt'
if $bb insmod /board-fw.ko; then exit 1; fi
echo RADIO_SHADOW_REJECTED=1
$bb mv /lib/firmware/updates/brcm /shadow
$bb mv /lib/firmware/brcm/*Xiaomi*.txt.zst /archive.zst
$bb mv /radio/*.txt /lib/firmware/brcm/
load 0
echo RADIO_PASS=1
trap - EXIT
$bb poweroff -f
