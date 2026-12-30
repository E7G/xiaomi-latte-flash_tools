#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -f /audio-test ] || exit 2
trap 'echo AUDIO_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
for image in stock integrated off scoped; do
    echo "AUDIO_TABLE=$image"
    $bb insmod "/$image.ko"
    $bb rmmod selector
done
echo "AUDIO_PASS=$($bb cat /audio-test)"
trap - EXIT
$bb poweroff -f
