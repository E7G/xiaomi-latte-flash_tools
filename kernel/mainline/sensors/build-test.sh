#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# A minimal, diskless comparison kernel. NOT an installable tablet image.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]] || {
    echo 'usage: bash build-test.sh linux-7.4.tar.xz NEW_OUTPUT' >&2
    exit 2
}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
archive=$(realpath -e -- "$1")
jobs=${JOBS:-4}
[[ $jobs =~ ^[1-9][0-9]*$ ]]
mkdir -- "$2"
result=$(realpath -e -- "$2")
work=$(mktemp -d -t latte-iio-build.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
[[ $work != *[[:space:]]* ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
export GIT_CEILING_DIRECTORIES="$work"
cd "$work"
cp --reflink=auto "$archive" linux-7.4.tar.xz
echo '59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  linux-7.4.tar.xz' | sha256sum -c -
tar --no-same-owner -xJf linux-7.4.tar.xz
tree=$work/linux-7.4
out=$work/build
mkdir "$out"
kmake() { make -s -C "$tree" O="$out" ARCH=x86_64 LOCALVERSION= "$@"; }
kmake tinyconfig
options=(64BIT PRINTK TTY SERIAL_8250 SERIAL_8250_CONSOLE
    BLK_DEV_INITRD RD_GZIP BINFMT_ELF BINFMT_SCRIPT
    DEVTMPFS SYSFS PROC_FS TMPFS SHMEM FUTEX MULTIUSER POSIX_TIMERS
    ACPI PCI DMI DMIID EFI EFI_STUB
    INPUT HID_SUPPORT HID HID_GENERIC UHID IIO HID_SENSOR_HUB
    HID_SENSOR_ACCEL_3D HID_SENSOR_GYRO_3D HID_SENSOR_MAGNETOMETER_3D
    HID_SENSOR_ALS HID_SENSOR_INCLINOMETER_3D HID_SENSOR_DEVICE_ROTATION
    PM INTEL_ISH_HID KALLSYMS)
flags=()
for name in "${options[@]}"; do flags+=(-e "$name"); done
"$tree/scripts/config" --file "$out/.config" "${flags[@]}"
kmake olddefconfig
for name in "${options[@]}"; do
    grep -qx "CONFIG_$name=y" "$out/.config" || { echo "missing $name" >&2; exit 1; }
done
[[ $(kmake kernelrelease) == 7.4.0 ]]
kmake -j"$jobs" bzImage
cp "$out/.config" "$result/test.config"
cp "$out/arch/x86/boot/bzImage" "$result/stock"
cd "$tree"
git apply "$here/compass-7.4.patch"
echo '881db22775d82129351e4ca0f86d2c3c6b621a1107daf230bc24983211feca00  drivers/iio/common/hid-sensors/hid-sensor-attributes.c' | sha256sum -c -
kmake -j"$jobs" bzImage
cmp "$out/.config" "$result/test.config"
cp "$out/arch/x86/boot/bzImage" "$result/compass"
cd "$result"
sha256sum stock compass test.config > SHA256SUMS
echo "VM test images only: $result"
