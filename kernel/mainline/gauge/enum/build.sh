#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build VM-only kernels in a separate directory from a verified upstream tarball.
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
tarball=$(realpath -e "$1")
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $tarball" | sha256sum -c -
mkdir -- "$2"
cd "$2"
out=$PWD
tar --no-same-owner -xJf "$tarball"
bash "$here/prepare.sh" linux-7.4 review
cd linux-7.4
f=drivers/acpi/x86/utils.c
kmake() { make -s O="$out/build" ARCH=x86_64 LOCALVERSION= "$@"; }
kmake tinyconfig
builtins=(64BIT PRINTK TTY SERIAL_8250 SERIAL_8250_CONSOLE BLK_DEV_INITRD RD_GZIP BINFMT_ELF BINFMT_SCRIPT
    DEVTMPFS SYSFS PROC_FS TMPFS SHMEM FUTEX MULTIUSER POSIX_TIMERS ACPI PCI DMI DMIID EFI EFI_STUB
    MODULES MODULE_UNLOAD KALLSYMS PM CPU_SUP_INTEL X86_INTEL_LPSS X86_PLATFORM_DEVICES
    SPI SERIAL_DEV_BUS PMIC_OPREGION PWM POWER_SUPPLY I2C GPIOLIB ACPI_TABLE_UPGRADE
    INPUT INPUT_EVDEV HID_SUPPORT HID HID_GENERIC HID_MULTITOUCH HIDRAW GPIO_CDEV
    I2C_HID I2C_HID_ACPI I2C_HID_OF REGULATOR BACKLIGHT_CLASS_DEVICE BACKLIGHT_LP855X)
modules=(X86_ANDROID_TABLETS BATTERY_BQ27XXX BATTERY_BQ27XXX_I2C LEDS_CLASS)
flags=()
for name in "${builtins[@]}"; do flags+=(-e "$name"); done
for name in "${modules[@]}"; do flags+=(-m "$name"); done
scripts/config --file "$out/build/.config" "${flags[@]}"
kmake olddefconfig
for name in "${builtins[@]}"; do grep -qx "CONFIG_$name=y" "$out/build/.config" || { echo "missing $name" >&2; exit 1; };done
for name in "${modules[@]}"; do grep -qx "CONFIG_$name=m" "$out/build/.config" || { echo "missing $name" >&2; exit 1; };done
[[ $(kmake kernelrelease) == 7.4.0 ]]
for kind in stock fixed; do
    if [[ $kind == fixed ]]; then
        cp "$out/review/$f" "$f"
        sha256sum -c "$out/review/SHA256SUMS"
    fi
    kmake -j"${JOBS:-4}" bzImage modules
    cp "$out/build/arch/x86/boot/bzImage" "$out/$kind"
    sha256sum "$f" "$out/build/.config" "$out/$kind" > "$out/$kind.sha256"
done
if cmp -s "$out/stock" "$out/fixed"; then exit 1; fi
