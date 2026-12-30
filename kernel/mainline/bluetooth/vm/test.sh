#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boot matched tiny kernels with synthetic ACPI tables and no passthrough.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $# == 2 && $EUID != 0 ]]
here=$(dirname "$(realpath -e "$0")")
pair=$(realpath -e "$1")
mkdir "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,proc,sys,dev} mod
cp "$here"/{latte-uart.c,Makefile} mod/
make -s -C "$pair/build" M="$work/mod" W=1 modules
cp mod/latte-uart.ko root/
install -m755 "$(command -v busybox)" root/bin/busybox
for app in cat awk readlink uname grep; do ln -s busybox "root/bin/$app"; done
install -m755 "$here/guest.sh" root/init
cp "$here/../check.sh" root/check.sh
cp "$pair/build/.config" "$out/test.config"
sha256sum root/latte-uart.ko "$pair"/{stock,fixed} > "$out/images.sha256"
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
for mode in stock hidden visible visible-fixed model vendor cpu path hid missing-uart; do
    variant=fixed
    model=Mipad2
    vendor='Xiaomi Inc'
    cpu=76
    hid=BCM2E9C
    raw=0
    present=0
    add=-19
    visible=0
    cp "$here/uart.asl" uart.asl
    case $mode in
        stock) variant=stock ;;
        hidden) present=1; add=0; visible=1 ;;
        visible|visible-fixed) if [[ $mode == visible ]]; then variant=stock; fi; raw=15; present=1; add=0; visible=1
            sed -i 's/_STA, Zero/_STA, 0x0F/' uart.asl ;;
        model) model=Mipad20 ;;
        vendor) vendor='Xiaomi Inc Test' ;;
        cpu) cpu=55 ;;
        path) sed -i 's/URT1/URT2/g' uart.asl ;;
        hid) hid=BCM2E9D; sed -i "s/BCM2E9C/$hid/" uart.asl ;;
        missing-uart) sed -i '/Name (_CRS/,/})/d' uart.asl ;;
    esac
    iasl -ve uart.asl > "$out/$mode.iasl"
    expected=1
    case $mode in
        stock|missing-uart) expected=2 ;;
        hidden|visible|visible-fixed) expected=3 ;;
    esac
    echo "$mode $hid $raw $visible $expected" > root/uart-vm
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    log="$out/$mode.log"
    echo "Testing $mode"
    timeout 75s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu "Westmere,family=6,model=$cpu,stepping=3,movbe=on,rdrand=on" -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-UART-TEST \
        -smbios "type=1,manufacturer=$vendor,product=$model" -smbios type=2,product=LATTE-UART-QEMU \
        -acpitable file=uart.aml -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$pair/$variant" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if ! grep -Fxq "UART_PASS=$mode" "$log" ||
       ! grep -Fxq "LATTE_UART present=$present add=$add child=$visible" "$log" ||
       grep -Eq 'UART_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:|ACPI (BIOS )?Error' "$log"; then
        tail -30 "$log"
        exit 1
    fi
    grep -E '^(UART_|LATTE_UART |CHECK_RESULT=)' "$log" >> "$out/result.txt"
done
cat "$out/result.txt"
