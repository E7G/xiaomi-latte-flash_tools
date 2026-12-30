#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Test the actual mkinitcpio image. Only disposable VM storage, no USB passthrough.
set -euo pipefail
export LC_ALL=C
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
slot=$(realpath -e "${1:?trial directory from arch/prepare.sh}")
ev=${2:?new evidence directory}
profile=${3:-generic}
smbios=()
case "$profile" in
    generic) marker='ML1: not a Mi Pad 2; skipping early USB serial' ;;
    no-udc)
        smbios=(-smbios 'type=1,manufacturer=Xiaomi Inc,product=Mipad2')
        marker='ML1: early ACM unavailable; continue to the normal userspace service' ;;
    *) echo "Expected generic or no-udc" >&2; exit 2 ;;
esac
(cd "$slot"; sha256sum --quiet -c SHA256SUMS)
mkdir "$ev"
ev=$(realpath -e "$ev")
(cd "$slot"; sha256sum vmlinuz initramfs-serial.img) > "$ev/tested.sha256"
tmp=$(mktemp -d -t ml1-root.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
root=$tmp/fit/@
mkdir -p "$root"/{dev,sys,proc,run,etc,usr/bin,usr/lib,sbin,tmp}
gcc -Os -static -Wall -Wextra -Werror -march=x86-64 "$here/switch-root.c" -o "$root/sbin/init"
printf 'NAME=ML1-test\nID=ml1-test\n' > "$root/usr/lib/os-release"
ln -s ../usr/lib/os-release "$root/etc/os-release"
touch "$root/ML1-ROOT-AT"
uuid=133317a7-4bbc-4083-8d38-a5e4dbece330
truncate -s 170M "$tmp/root.img"
mkfs.btrfs -q -f --nodiscard -U "$uuid" -O ^block-group-tree --subvol rw:@ -r "$tmp/fit" "$tmp/root.img"
firm=${OVMF_DIR:-/usr/share/edk2/x64}
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
if [[ ! -f $code ]]; then
    code=$firm/OVMF_CODE_4M.fd
    vars=$firm/OVMF_VARS_4M.fd
fi
cp "$vars" "$tmp/vars.fd"
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
rc=0
timeout 180s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
    -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on,avx=off,avx2=off,bmi1=off,bmi2=off \
    -smp 2 -m 1800 -nodefaults -no-reboot -nic none -display none -monitor none -serial stdio \
    "${smbios[@]}" \
    -drive "if=pflash,format=raw,readonly=on,file=$code" \
    -drive "if=pflash,format=raw,file=$tmp/vars.fd" \
    -device qemu-xhci,id=hc -drive "if=none,id=rootfs,format=raw,file=$tmp/root.img,snapshot=on" \
    -device usb-storage,bus=hc.0,drive=rootfs \
    -kernel "$slot/vmlinuz" -initrd "$slot/initramfs-serial.img" \
    -append "console=ttyS0,115200 root=UUID=$uuid rw rootfstype=btrfs rootflags=subvol=@ rootwait module.sig_enforce=1 loglevel=7 systemd.show_status=1 systemd.log_color=no systemd.log_target=console rd.systemd.unit=initrd.target panic=5" > "$ev/log" 2>&1 || rc=$?
tr -d '\r' < "$ev/log" > "$ev/console"
if ((rc)) || ! grep -F "$marker" "$ev/console" ||
    ! grep -F 'Switching root.' "$ev/console" ||
    ! grep -Fx ML1_SWITCH_ROOT_PASS "$ev/console" ||
    grep -Eq 'Kernel panic|ML1_SWITCH_ROOT_FAIL|ML1: early ACM bound|BUG:|Oops:' "$ev/console"; then
    tail -25 "$ev/console" >&2
    exit 1
fi
(cd "$slot"; sha256sum --quiet -c "$ev/tested.sha256")
echo "PASS: $profile from Btrfs /@ using signed-module enforcement" | tee "$ev/result"
