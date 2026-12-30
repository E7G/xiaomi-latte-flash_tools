#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
tree=$(realpath -e "$1")
mkdir "$2"
out=$(realpath -e "$2")
kmake() { make -s -C "$tree" O="$out" ARCH=x86_64 LOCALVERSION= "$@"; }
kmake tinyconfig
options=(64BIT PRINTK TTY SERIAL_8250 SERIAL_8250_CONSOLE
    BLK_DEV_INITRD RD_GZIP BINFMT_ELF BINFMT_SCRIPT DEVTMPFS SYSFS PROC_FS
    TMPFS SHMEM FUTEX MULTIUSER POSIX_TIMERS ACPI PCI DMI DMIID EFI EFI_STUB
    FW_LOADER FW_LOADER_COMPRESS FW_LOADER_COMPRESS_XZ FW_LOADER_COMPRESS_ZSTD
    CRYPTO_LIB_SHA256 MODULES MODULE_UNLOAD KALLSYMS INPUT INPUT_EVDEV HID_SUPPORT HID HID_GENERIC
    HID_MULTITOUCH HIDRAW GPIOLIB GPIO_CDEV I2C I2C_HID I2C_HID_OF I2C_HID_ACPI
    PM REGULATOR ACPI_TABLE_UPGRADE PWM BACKLIGHT_CLASS_DEVICE BACKLIGHT_LP855X)
flags=()
for name in "${options[@]}"; do flags+=(-e "$name"); done
"$tree/scripts/config" --file "$out/.config" "${flags[@]}"
kmake olddefconfig
for name in "${options[@]}"; do
    grep -qx "CONFIG_$name=y" "$out/.config" || { echo "missing $name" >&2; exit 1; }
done
[[ $(kmake kernelrelease) == 7.4.0 ]]
kmake -j"${JOBS:-4}" bzImage modules
