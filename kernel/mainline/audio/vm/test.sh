#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
tree=$(realpath -e "$1")
k=$(realpath -e "$2")
table=sound/soc/intel/common/soc-acpi-intel-cht-match.c
selector=sound/soc/soc-acpi.c
[[ $(cat "$k/include/config/kernel.release") == 7.4.0 ]]
echo "2d4988e369b03d1d1ae40182d69fdd21adfee070f37b88325f9b616d00d95a14  $tree/$table" | sha256sum -c -
echo "e53b53485f0ceca766dcb2dddecd65762c5afa064cdb3ce61464172cfcfebbf7  $tree/$selector" | sha256sum -c -
mkdir -- "$3"
out=$(realpath -e "$3")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export GIT_CEILING_DIRECTORIES="$work"
mkdir -p root/{bin,proc,sys,dev} fixture "$(dirname "$table")"
cp "$here"/{selector.c,Makefile} fixture/
cp "$tree/$selector" fixture/selector.inc
for variant in stock integrated off scoped; do
    cp "$tree/$table" "$table"
    case "$variant" in
        integrated)
            git apply --include="$table" "$here/../../patches/05-audio.patch"
            echo "874f887e8dce812a5d63edec1a2cefc0db90b45a01c98e92ae29340bbcdf7248  $table" | sha256sum -c - ;;
        off|scoped)
            git apply "$here/../scoped.patch"
            echo "90cff0d2d2a3c02d34cfc1390b22e9cb5eb4f64f5790ff23ed7f9a20e2e07692  $table" | sha256sum -c - ;;
    esac
    cp "$table" fixture/match.inc
    enable=1
    if [[ $variant == off ]]; then enable=0; fi
    make -s SIMULATE_MACH="$enable" -C "$k" M="$work/fixture" W=1 modules
    cp fixture/selector.ko "root/$variant.ko"
done
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
sha256sum root/*.ko "$table" fixture/selector.inc > "$out/SHA256SUMS"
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
none='-,-,-'
rt='10EC5659,cht-bsw-rt5659,intel/fw_sst_22a8.bin'
for mode in tablet s-form address bus mode speed partial duplicate order model vendor path uid hidden android both cid no-resource disabled other-codec conflict; do
    vendor='Xiaomi Inc'
    model=Mipad2
    stock=$none
    integrated=$rt
    scoped=$none
    cp "$here/codec.asl" codec.asl
    case $mode in
        s-form|partial|duplicate|order)
            first=0x0037; last=0x0034
            case $mode in
                s-form) scoped=$rt ;;
                duplicate) last=0x001B ;;
                order) first=0x0034; last=0x0037 ;;
            esac
            for addr in "$first" "$last"; do
                sed -n '/I2cSerialBus (0x001B/,+1p' "$here/codec.asl" | sed "s/0x001B/$addr/" > extra
                sed -i -e '/^                })/e cat extra' codec.asl
                if [[ $mode == partial ]]; then break; fi
            done ;;
        address) sed -i 's/0x001B/0x001C/' codec.asl ;;
        bus) sed -i 's/PCI0.I2C2"/PCI0.I2C5"/' codec.asl ;;
        mode) sed -i 's/Mode7Bit/Mode10Bit/' codec.asl ;;
        speed) sed -i 's/400000/100000/' codec.asl ;;
        tablet) scoped=$rt ;;
        model) model=Mipad20 ;;
        vendor) vendor='Xiaomi Inc Test' ;;
        path) sed -i 's/RTK3/RTK9/' codec.asl ;;
        uid) sed -i 's/_UID, 2/_UID, 3/' codec.asl ;;
        hidden) sed -i 's/_STA, 0x0F/_STA, Zero/' codec.asl; integrated=$none ;;
        android) sed -i 's/_STA, 0x0F/_STA, 0/;s/_STA, Zero/_STA, 0x0F/' codec.asl ;;
        both) sed -i 's/_STA, Zero/_STA, 0x0F/' codec.asl ;;
        cid) sed -i '/Device (RTK3)/,$s/Name (_HID, "10EC5659")/Name (_HID, "LATX0005")/' codec.asl ;;
        no-resource) sed -i '/Name (_CRS/,/})/d' codec.asl ;;
        disabled) sed -i 's/_STA, 0x0F/_STA, 0x0D/' codec.asl ;;
        other-codec|conflict)
            if [[ $mode == conflict ]]; then
                sed -i '/Device (LPEA)/i\        Device (OTH1) { Name (_HID, "10EC5672") }' codec.asl
            else
                sed -i 's/10EC5659/10EC5672/g' codec.asl
            fi
            stock='10EC5672,cht-bsw-rt5672,intel/fw_sst_22a8.bin'
            scoped=$stock
            if [[ $mode == other-codec ]]; then integrated=$stock; fi ;;
    esac
    off=$stock
    iasl -ve codec.asl > "$out/$mode.iasl"
    cp codec.aml "$out/$mode.aml"
    echo "$mode" > root/audio-test
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    log=$out/$mode.log
    echo "Testing $mode"
    timeout 75s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -acpitable file=codec.aml -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-AUDIO-TEST \
        -smbios "type=1,manufacturer=$vendor,product=$model" -smbios type=2,product=LATTE-AUDIO-QEMU \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$k/arch/x86/boot/bzImage" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    for variant in stock integrated off scoped; do
        echo "AUDIO_TABLE=$variant"
        echo "AUDIO_SELECT=${!variant}"
    done > expected
    echo "AUDIO_PASS=$mode" >> expected
    if ! diff -u expected <(grep '^AUDIO_' "$log") ||
       grep -Eq 'WARNING:|BUG:|Oops:|Kernel panic|Call Trace:|ACPI (BIOS )?Error' "$log"; then
        tail -25 "$log"
        exit 1
    fi
    grep '^AUDIO_' "$log" >> "$out/result.txt"
done
python3 -IB "$here/compare-aml.py" "$out"
echo "cb45755aa80b61b6ff043d75b9ecb4303b96264d7c4b9f492d62f1acce804182  $out/result.txt" | sha256sum -c -
