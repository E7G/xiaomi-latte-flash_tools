#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
bb=/bin/busybox
export PATH=/bin LD_LIBRARY_PATH=/lib
[ "$$" = 1 ] && [ -f /latte-storage-test ] || exit 2
trap 'echo STORAGE_FAIL; $bb poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
$bb mount -t devtmpfs devtmpfs /dev
[ "$($bb cat /sys/class/dmi/id/board_name)" = LATTE-STORAGE-QEMU ]
[ "$($bb uname -r)" = 7.3.11-arch1-2 ]
[ ! -e /sys/module/mmc_core ]
[ ! -e /sys/module/rpmb_core ]
# No physical media. Use the ACPI modalias on the tablet, not a PCI alias.
/bin/modprobe 'acpi:80860F14:'
[ -d /sys/bus/platform/drivers/sdhci-acpi ]
[ -d /sys/module/sdhci_acpi ]
[ -d /sys/module/sdhci ]
[ -d /sys/module/mmc_core ]
echo STORAGE_HOST=sdhci-acpi
if [ -f /negative ]; then
    if /bin/modprobe mmc:block; then exit 1; fi
    [ ! -e /sys/module/mmc_block ]
    echo STORAGE_REJECT=missing-rpmb-core
else
    /bin/modprobe mmc:block
    [ -d /sys/module/mmc_block ]
    [ -d /sys/module/rpmb_core ]
    $bb grep -qw btrfs /proc/filesystems
    echo STORAGE_BLOCK=mmc_block,rpmb_core,btrfs
fi
echo STORAGE_PASS=1
trap - EXIT
$bb poweroff -f
