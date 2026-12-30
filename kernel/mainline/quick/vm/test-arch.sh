#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# No disks or passthrough. Run ONLY the signed Arch reference in QEMU.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
here=$(dirname "$(realpath -e "$0")")
packages=$(realpath -e "$1")
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,sys,proc,dev}
. "$here/../../touch/vm/arch.sh"
stage_arch storage
dst=root/lib/modules/$version
mkdir spare
files=(mmc/core/{mmc_core,mmc_block} mmc/host/{sdhci,sdhci-acpi} misc/rpmb-core)
members=()
for file in "${files[@]}"; do
    members+=("usr/lib/modules/$version/kernel/drivers/$file.ko.zst")
done
bsdtar -C packages -xf "$packages/linux-$pkgver" "${members[@]}"
for member in "${members[@]}"; do
    [[ $(modinfo -F vermagic "packages/$member") == "$version "* ]]
    cp "packages/$member" "$dst/"
done
modinfo -F alias "$dst/sdhci-acpi.ko.zst" | grep -Fx 'acpi*:80860F14:*'
modinfo -F depends "$dst/mmc_block.ko.zst" | tr ',' '\n' | grep -Fx 'rpmb-core'
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
touch root/latte-storage-test
firm=${OVMF_DIR:-/usr/share/edk2/x64}
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
for mode in complete negative; do
    if [[ $mode == negative ]]; then
        mv "$dst/rpmb-core.ko.zst" spare/
        touch root/negative
    fi
    depmod -b "$work/root" "$version"
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    rc=0
    bash "$here/../mipad2" config "$k/.config" "$version" rd.gz > "$out/$mode.config.txt" || rc=$?
    if [[ $mode == negative ]]; then
        [[ $rc == 1 ]]
        grep -F "主归档 $version 缺少或重复：rpmb-core" "$out/$mode.config.txt"
    else
        [[ $rc == 0 ]]
        grep -F '主归档找到 init 和所列必需模块的唯一路径' "$out/$mode.config.txt"
    fi
    cp "$vars" vars.fd
    log=$out/$mode.log
    timeout 90s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios type=2,product=LATTE-STORAGE-QEMU \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if grep -E 'STORAGE_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:' "$log"; then exit 1; fi
    if [[ $mode == negative ]]; then
        grep -F 'mmc_block: Unknown symbol rpmb_dev_register' "$log"
    elif grep -E 'Unknown symbol|Invalid ELF' "$log"; then
        exit 1
    fi
    grep -Fx STORAGE_PASS=1 "$log"
    grep '^STORAGE_' "$log" >> "$out/result.txt"
done
diff -u - "$out/result.txt" <<'EXPECTED'
STORAGE_HOST=sdhci-acpi
STORAGE_BLOCK=mmc_block,rpmb_core,btrfs
STORAGE_PASS=1
STORAGE_HOST=sdhci-acpi
STORAGE_REJECT=missing-rpmb-core
STORAGE_PASS=1
EXPECTED
