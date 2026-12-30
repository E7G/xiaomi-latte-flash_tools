#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build a separate trial directory. No bootloader changes, post hooks or module install.
set -euo pipefail
export LC_ALL=C TERM=dumb
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
rel=7.4.0-mipad2-ml1
[[ $# == 2 ]] || { echo 'Usage: bash arch/prepare.sh ARTIFACTS NEW_DIRECTORY' >&2; exit 2; }
art=$(realpath -e "$1")
out=$(realpath -m "$2")
[[ ! -e "$2" && ! -L "$2" && -d $(dirname "$out") ]] || { echo 'Need a new output directory' >&2; exit 2; }
case "$out/" in /boot/*|/etc/*|/usr/*|/var/lib/mipad2-kernel/*) echo 'Not an installation tool' >&2; exit 2;; esac
for tool in mkinitcpio lsinitcpio python3 openssl modinfo depmod modprobe zstd; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }
done
(cd "$here/.."; sha256sum --quiet -c SHA256SUMS)
(cd "$here"; sha256sum --quiet -c SHA256SUMS)
(cd "$art"; sha256sum --quiet --strict -c SHA256SUMS)
cmp "$art/patched.sha256" "$here/../patched.sha256"
config="$art/config-$rel"
image="$art/vmlinuz-$rel"
archive="$art/modules-$rel.tar.zst"
python3 -B "$here/verify-pair.py" "$art"
sh "$here/../tools/config.sh" "$config" mainline-7.4 >/dev/null
for sym in DMIID CONFIGFS_FS USB_U_SERIAL USB_F_ACM USB_GADGET RD_ZSTD BINFMT_SCRIPT MMC_BLOCK; do
    grep -Fxq "CONFIG_$sym=y" "$config" || { echo "Missing built-in $sym" >&2; exit 1; }
done
grep -Fxq '# CONFIG_USB_ETH is not set' "$config"
work=$(mktemp -d -- "$(dirname "$out")/.ml1-prepare.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/root" "$work/readback" "$work/result"
slot=$work/result
tar --zstd --no-same-owner --no-same-permissions -xf "$archive" -C "$work/root"
mods="$work/root/lib/modules/$rel"
python3 -B "$here/../tools/modules.py" "$mods" "$art/module-cert.der" "$rel" > "$work/modules.json"
cmp "$art/modules.json" "$work/modules.json"
depmod -b "$work/root" "$rel"
python3 -B "$here/test-pci.py" "$work/root"
cp "$image" "$slot/vmlinuz"
export ML1_HOOK_DIR="$here" MKINITCPIO_INSTALL="$here:/usr/lib/initcpio/install"
initrd=$slot/initramfs-serial.img
# The absolute -k path lets mkinitcpio resolve kernelrelease from the image,
# not uname(2) or a similarly named image installed on the builder.
mkinitcpio --nopost -n -r "$work/root" -k "$slot/vmlinuz" -c "$here/arch.conf" -g "$initrd" 2>&1 | tee "$slot/mkinitcpio.log"
lsinitcpio -l "$initrd" >"$slot/contents.txt"
(cd "$work/readback"; lsinitcpio -x "$initrd" >/dev/null)
name=mipad2-initrd-usb-serial
unit=usr/lib/systemd/system
for f in init etc/initrd-release usr/lib/systemd/systemd usr/bin/{sh,sleep,cat,mkdir,ln} \
         usr/lib/udev/rules.d/{60-persistent-storage,64-btrfs}.rules \
         "$unit"/{modprobe@.service,initrd-switch-root.service,sys-kernel-config.mount} \
         "$unit/initrd.target.wants/$name.service" "$unit/sysinit.target.wants/sys-kernel-config.mount"; do
    grep -Fxq "$f" "$slot/contents.txt" || { echo "Missing $f" >&2; exit 1; }
done
helper="$work/readback/usr/local/libexec/$name"
test -x "$helper"
cmp "$here/$name" "$helper"
cmp "$here/$name.service" "$work/readback/$unit/$name.service"
for f in "initrd.target.wants/$name.service" sysinit.target.wants/sys-kernel-config.mount; do
    target=$(readlink "$work/readback/$unit/$f")
    [[ $target == "/$unit/${f##*/}" || $target == "../${f##*/}" ]]
done
# Check every actual embedded module against the CMS-verified source bytes.
embedded="$work/readback/usr/lib/modules"
[[ $(ls -A "$embedded") == "$rel" ]]
mapfile -t found < <(cd "$embedded/$rel"; find kernel -name '*.ko*' -print | sort)
[[ ${#found[@]} == 2 && ${found[0]} == kernel/fs/autofs/autofs4.ko.zst && ${found[1]} == kernel/fs/erofs/erofs.ko.zst ]]
for obj in "${found[@]}"; do cmp "$embedded/$rel/$obj" "$mods/$obj"; done
cmp "$image" "$slot/vmlinuz"
(cd "$art"; sha256sum "vmlinuz-$rel" "modules-$rel.tar.zst" module-cert.der) > "$slot/inputs.sha256"
(cd "$slot"; sha256sum -- * > SHA256SUMS)
mv -T --no-clobber "$slot" "$out"
[[ ! -e $slot ]]
echo "Verified serial trial files (not installed): $out"
