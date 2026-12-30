#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
[ "$$" = 1 ] && [ -r /expected-release ] || exit 1
trap 'echo AUD1_FAIL; $bb poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t sysfs sysfs /sys
[ -d /sys/firmware/efi ] && [ "$($bb uname -r)" = "$($bb cat /expected-release)" ] || exit 1
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-AUDIO-QEMU ] || exit 1
[ "$($bb cat /sys/module/module/parameters/sig_enforce)" = Y ] || exit 1
echo 'file drivers/base/platform.c +p' > /proc/dynamic_debug/control
for mod in $($bb cat /order); do
    $bb insmod "/$mod.ko"
    [ -d "/sys/module/$(echo "$mod" | $bb tr - _)" ]
    echo "AUD1_MOD=$mod"
done
[ -d /sys/bus/platform/drivers/intel_sst_acpi ]
[ -d /sys/bus/platform/drivers/cht-bsw-rt5659 ]
[ -d /sys/bus/i2c/drivers/rt5659 ]
[ -d /sys/bus/platform/devices/808622A8:00 ]
[ ! -e /sys/bus/platform/devices/cht-bsw-rt5659 ]
[ ! -e /sys/bus/platform/devices/808622A8:00/driver ]
$bb losetup /dev/loop0 /root.btrfs
$bb mount -t btrfs -o ro,rescue=nologreplay /dev/loop0 /mnt
[ "$($bb cat /mnt/marker)" = latte-aud1 ] || exit 1
echo AUD1_BTRFS_OK
/ipc
echo "AUD1_GUEST=$($bb uname -r)"
trap - EXIT
$bb poweroff -f
