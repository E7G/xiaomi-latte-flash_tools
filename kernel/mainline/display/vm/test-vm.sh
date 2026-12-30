#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Requires a clean Linux 7.4 source, diskless 7.4.0 test build, and new result directory.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
tree=$(realpath -e "$1")
k=$(realpath -e "$2")
map=drivers/gpu/drm/i915/display/intel_display_power_map.c
[[ $(cat "$k/include/config/kernel.release") == 7.4.0 ]]
echo "a75a2caff129348c4c825b7641c44586f35bf3e5b194713c197301a884a03bca  $tree/$map" | sha256sum -c -
mkdir -- "$3"
out=$(realpath -e "$3")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,proc,sys,dev,tmp} fixture "$(dirname "$map")"
cp "$tree/$map" "$map"
cp "$here"/{probe.c,Makefile} fixture/
for image in stock patched; do
    if [[ $image == patched ]]; then
        git apply "$here/../chv-init.patch"
        echo "01c1311d635966dab3791fddbcee882a447b5309d6968980d7648796194981f3  $map" | sha256sum -c -
    fi
    cp "$map" fixture/map.inc
    make -s -C "$k" M="$work/fixture" W=1 modules
    cp fixture/probe.ko "root/$image.ko"
done
if cmp -s root/stock.ko root/patched.ko; then exit 1; fi
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
touch root/display-map-guest
sha256sum root/*.ko "$map" > "$out/SHA256SUMS"
sha256sum < "$k/arch/x86/boot/bzImage" | sed 's/  -$/  bzImage/' >> "$out/SHA256SUMS"
firm=${OVMF_DIR:-/usr/share/edk2/x64}
if [[ -z ${OVMF_DIR:-} && ! -r $firm/OVMF_CODE.4m.fd ]]; then firm=/usr/share/OVMF; fi
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
if [[ ! -r $code ]]; then
    code=$firm/OVMF_CODE_4M.fd
    vars=$firm/OVMF_VARS_4M.fd
fi
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
for mode in tablet other-model other-vendor; do
    vendor='Xiaomi Inc'
    model=Mipad2
    case $mode in
        other-model) model=Mipad20 ;;
        other-vendor) vendor='Xiaomi Inc Test' ;;
    esac
    echo "$mode" > root/mode
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    log=$out/$mode.log
    echo "Testing $mode"
    timeout 75s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-MAP-TEST \
        -smbios "type=1,manufacturer=$vendor,product=$model" -smbios type=2,product=LATTE-MAP-QEMU \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$k/arch/x86/boot/bzImage" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if ! grep -Fxq "MAP_PASS=$mode" "$log" || [[ $(grep -c '^MAP_CASE=' "$log") != 18 ]] ||
        grep -Eq 'MAP_FAIL|MAP_MISMATCH|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:' "$log"; then
        tail -25 "$log"
        exit 1
    fi
    grep '^MAP_' "$log" >> "$out/result.txt"
done
[[ $(grep -c ' skip=1$' "$out/result.txt") == 2 ]]
cat "$out/result.txt"
