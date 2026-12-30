#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Minimal test kernels only. No radio driver, no hardware access.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
tarball=$(realpath -e "$1")
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $tarball" | sha256sum -c -
mkdir "$2"
cd "$2"
out=$PWD
tar --no-same-owner -xJf "$tarball"
cd linux-7.4
f=drivers/acpi/x86/utils.c
echo "0330ce0ad99094ca431c42f9410850a9fbc111f075f4c470e201dd8458a03bcd  $f" | sha256sum -c -
git apply --check "$here/../bcm2e9c.patch"
kmake() { make -s O="$out/build" ARCH=x86_64 LOCALVERSION= "$@"; }
kmake tinyconfig
options=(64BIT PRINTK TTY SERIAL_8250 SERIAL_8250_CONSOLE SERIAL_DEV_BUS
    BLK_DEV_INITRD RD_GZIP BINFMT_ELF BINFMT_SCRIPT DEVTMPFS SYSFS PROC_FS
    TMPFS SHMEM FUTEX MULTIUSER POSIX_TIMERS ACPI PCI DMI DMIID EFI EFI_STUB
    MODULES MODULE_UNLOAD KALLSYMS PM CPU_SUP_INTEL)
flags=()
for name in "${options[@]}"; do flags+=(-e "$name"); done
scripts/config --file "$out/build/.config" "${flags[@]}" -d BT
kmake olddefconfig
for name in "${options[@]}"; do
    grep -qx "CONFIG_$name=y" "$out/build/.config" || { echo "missing $name" >&2; exit 1; }
done
[[ $(kmake kernelrelease) == 7.4.0 ]]
for variant in stock fixed; do
    if [[ $variant == fixed ]]; then git apply "$here/../bcm2e9c.patch"; fi
    kmake -j"${JOBS:-4}" bzImage modules
    if [[ $variant == fixed ]]; then
        echo "3cdd995ce34e163d9e180eb022ba629b9a0574133aac3e0281466da816c024b6  $f" | sha256sum -c -
    fi
    cp "$out/build/arch/x86/boot/bzImage" "$out/$variant"
    sha256sum "$f" "$out/$variant" "$out/build/.config" > "$out/$variant.sha256"
done
if cmp -s "$out/stock" "$out/fixed"; then exit 1; fi
