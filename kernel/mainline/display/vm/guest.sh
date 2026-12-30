#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -f /display-map-guest ] || exit 2
trap 'echo MAP_FAIL; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
mode=$($bb cat /mode)
for image in stock patched; do
    skip=0
    if [ "$image:$mode" = patched:tablet ]; then skip=1; fi
    echo "MAP_TEST=$image,$mode"
    $bb insmod "/$image.ko" expect_skip="$skip"
    $bb rmmod probe
done
echo "MAP_PASS=$mode"
trap - EXIT
$bb poweroff -f
