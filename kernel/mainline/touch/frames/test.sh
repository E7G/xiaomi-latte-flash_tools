#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 4 ]]
here=$(dirname "$(realpath -e "$0")")
vm=$(realpath -e "$1")
stock=$(realpath -e "$2")
fixed=$(realpath -e "$3")
mkdir "$4"
out=$(realpath -e "$4")
cmp "$stock/.config" "$fixed/.config"
cmp "$stock/Module.symvers" "$fixed/Module.symvers"
[[ $(cat "$stock/include/config/kernel.release") == 7.4.0 ]]
[[ $(cat "$fixed/include/config/kernel.release") == 7.4.0 ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,proc,sys,dev,tmp,control,lib/modules/7.4.0} fixture control
touch root/lib/modules/7.4.0/modules.dep root/latte-touch-guest
cp "$vm/Makefile" fixture/
cp "$vm/../module/Makefile" control/
python3 -IB "$here/fixture.py" "$vm"
gcc -O2 -Wall -Wextra -Werror -static -o root/reader reader.c
bash "$vm/../build.sh" module "$stock"
cp module/latte-touch.ko root/
make -s -C "$stock" M="$work/fixture" W=1 modules
make -s -C "$stock" M="$work/control" W=1 modules
cp fixture/latte-mock.ko root/
cp control/latte-touch.ko root/control/
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
cp "$vm"/../{check,try}.sh root/
for app in sh cat awk readlink uname id dirname insmod rmmod modprobe modinfo sleep; do ln -s busybox "root/bin/$app"; done
cp "$vm/test.asl" test.asl
iasl -ve test.asl > "$out/fixture.iasl"
python3 -IB "$vm/resources.py" test.aml
sha256sum root/*.ko root/control/*.ko root/reader test.aml > "$out/SHA256SUMS"
firm=${OVMF_DIR:-/usr/share/edk2/x64}
if [[ -z ${OVMF_DIR:-} && ! -r $firm/OVMF_CODE.4m.fd ]]; then firm=/usr/share/OVMF; fi
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
if [[ ! -r $code ]]; then code=$firm/OVMF_CODE_4M.fd; vars=$firm/OVMF_VARS_4M.fd; fi
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
for mode in stock fixed model vendor; do
    vendor='Xiaomi Inc'
    model=Mipad2
    k=$fixed
    case $mode in
        stock) k=$stock ;;
        model) model=Mipad20 ;;
        vendor) vendor='Xiaomi Inc Test' ;;
    esac
    image=$k/arch/x86/boot/bzImage
    sha256sum < "$image" | sed "s/  -$/  $mode.bzImage/" >> "$out/SHA256SUMS"
    echo "$mode" > root/mode
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    log=$out/$mode.log
    timeout 75s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-I2C-TEST \
        -smbios "type=1,manufacturer=$vendor,product=$model" -smbios type=2,product=LATTE-I2C-QEMU \
        -acpitable file=test.aml -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    grep -Fx "FRAME_PASS=$mode" "$log"
    if grep -E 'FRAME_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:' "$log"; then exit 1; fi
    [[ $(grep -c '^FTSC_FRAME=1,1234,2345,' "$log") == 2 ]]
    [[ $(grep -c '^FTSC_FRAME=1,1334,2445,' "$log") == 2 ]]
    [[ $(grep -Fxc 'FTSC_FRAME=0,-1,-1,-1' "$log") == 4 ]]
    if [[ $mode == fixed ]]; then
        if grep -E 'FTSC_FRAME=filtered|incomplete report' "$log"; then exit 1; fi
    else
        [[ $(grep -Fxc 'FTSC_FRAME=filtered' "$log") == 2 ]]
        for size in 11 1; do
            [[ $(grep -Fc "incomplete report (10/$size)" "$log") == 1 ]]
        done
    fi
    grep -E '^(FRAME_|FTSC_FRAME)' "$log" >> "$out/result.txt"
done
sha256sum "$out/result.txt"
