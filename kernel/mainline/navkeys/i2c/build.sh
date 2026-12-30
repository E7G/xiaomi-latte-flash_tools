#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
export LC_ALL=C
umask 077
tree=$(realpath -e "$1")
mkdir "$2"
out=$(realpath -e "$2")
kmake() { make -s -C "$tree" O="$out" ARCH=x86_64 LOCALVERSION= "$@"; }
kmake tinyconfig
options=(64BIT PRINTK TTY SERIAL_8250 SERIAL_8250_CONSOLE
    BLK_DEV_INITRD RD_GZIP BINFMT_ELF BINFMT_SCRIPT DEVTMPFS SYSFS PROC_FS
    TMPFS TMPFS_XATTR SHMEM FUTEX MULTIUSER POSIX_TIMERS ACPI PCI DMI DMIID EFI EFI_STUB
    MODULES MODULE_UNLOAD KALLSYMS INPUT INPUT_EVDEV HID_SUPPORT HID HID_GENERIC
    HID_MULTITOUCH HIDRAW GPIOLIB GPIO_CDEV I2C I2C_HID I2C_HID_OF I2C_HID_ACPI
    PM REGULATOR NET UNIX CGROUPS FHANDLE EPOLL SIGNALFD TIMERFD EVENTFD
    INOTIFY_USER FILE_LOCKING BPF_SYSCALL NAMESPACES SECCOMP SECCOMP_FILTER
    MEMFD_CREATE SYSVIPC SYSCTL)
flags=()
for name in "${options[@]}";do flags+=(-e "$name");done
"$tree/scripts/config" --file "$out/.config" "${flags[@]}"
kmake olddefconfig
for name in "${options[@]}";do
    grep -qx "CONFIG_$name=y" "$out/.config" || { echo "missing $name" >&2; exit 1; }
done
[[ $(kmake kernelrelease) == 7.4.0 ]]
kmake -j"${JOBS:-5}" bzImage modules
