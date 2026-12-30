#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 5 ]]
here=$(dirname "$(realpath -e "$0")")
pkg=$(realpath -e "$1")
pair=$(realpath -e "$2")
k=$(realpath -e "$3")
image=$(realpath -e "$4")
mkdir -- "$5"
out=$(realpath -e "$5")
version=$(cat "$k/include/config/kernel.release")
[[ $version == 7.4.0 || $version == 7.3.11-arch1-2 ]]
echo "901efc603f0a7dd877b5b4b2f957af6ae47205cdbf92f19609da39af796a25eb  $pkg" | sha256sum -c -
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p module root/{sys,proc,dev,bin,radio}
cp "$here/board-fw.c" module/
echo 'obj-m := board-fw.o' > module/Makefile
make -s -C "$k" M="$work/module" W=1 modules
cp module/board-fw.ko root/
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
touch root/latte-fw-guest
bsdtar -C root -xf "$pkg" 'usr/lib/firmware/brcm/brcmfmac4356-pcie*' 'usr/lib/firmware/cypress/cyfmac4356-pcie*'
mv root/usr/lib/firmware/cypress root/cypress
mv root/usr/lib root/lib
cp "$pair"/usr/lib/firmware/brcm/{BCM4356A2.hcd,'brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt'} root/radio/
(cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
firm=${OVMF_DIR:-/usr/share/edk2/x64}
if [[ -z ${OVMF_DIR:-} && ! -r $firm/OVMF_CODE.4m.fd ]]; then firm=/usr/share/OVMF; fi
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
if [[ ! -r $code ]]; then code=$firm/OVMF_CODE_4M.fd; vars=$firm/OVMF_VARS_4M.fd; fi
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
cp "$vars" vars.fd
timeout 110s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
    -cpu Westmere,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
    -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-FW-TEST \
    -smbios "type=1,manufacturer=Xiaomi Inc,product=Mipad2" -smbios type=2,product=LATTE-FW-QEMU \
    -drive "if=pflash,format=raw,readonly=on,file=$code" \
    -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
    -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$out/guest.log"
if grep -E 'RADIO_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:' "$out/guest.log"; then exit 1; fi
sed -nE 's/^(\[ *[CT][0-9]+\] )?(RADIO_.*)$/\2/p' "$out/guest.log" > "$out/result.txt"
grep -Fx "RADIO_KERNEL=$version" "$out/result.txt"
grep -Fx RADIO_PASS=1 "$out/result.txt"
grep -Fx RADIO_SHADOW_REJECTED=1 "$out/result.txt"
[[ $(grep '^RADIO_COMPLETE=' "$out/result.txt") == $'RADIO_COMPLETE=11\nRADIO_COMPLETE=8\nRADIO_COMPLETE=0\nRADIO_COMPLETE=0' ]]
sha256sum "$out/result.txt"
tail -n +2 "$out/result.txt" | sha256sum | grep -F 'ea8f2577c79ad6ea297878d31d2d8ef055d8a2785c0de4ccef6224c218466731'
