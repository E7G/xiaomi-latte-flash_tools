#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# No sudo, host module loading, physical disks, networking or passthrough.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $(uname -m) == x86_64 ]]
arch=0
if [[ $# == 3 && $1 == --arch ]]; then arch=1; shift; fi
[[ $# == 2 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
packages=$(realpath -e "$1")
mkdir "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,proc,sys,dev,tmp} fixture
if (( arch )); then
    . "$here/arch.sh"
else
    version=7.4.0
    k=$packages
    image=$k/arch/x86/boot/bzImage
    mkdir -p root/lib/modules/7.4.0
    touch root/lib/modules/7.4.0/modules.dep
fi
[[ $(cat "$k/include/config/kernel.release") == "$version" ]]
bash "$here/../build.sh" module "$k"
cp module/latte-touch.ko root/
cp "$here"/{latte-mock.c,Makefile} fixture/
make -s -C "$k" M="$work/fixture" W=1 modules
cp fixture/latte-mock.ko root/
gcc -O2 -Wall -Wextra -Werror -static -o root/reader "$here/reader.c"
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
cp "$here"/../{check,try}.sh root/
for app in sh cat awk readlink uname id dirname insmod rmmod modprobe modinfo sleep; do ln -s busybox "root/bin/$app"; done
if (( arch )); then stage_arch; fi
touch root/latte-touch-guest
cp "$k/.config" "$out/test.config"
sha256sum root/*.ko root/reader > "$out/SHA256SUMS"
sha256sum < "$image" | sed 's/  -$/  bzImage/' >> "$out/SHA256SUMS"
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
for mode in hidden occupied visible disabled absent wrong-parent wrong-model conflict noreset atmel alternate-focal busy4a busy4b; do
    model=Mipad2
    cp "$here/test.asl" test.asl
    case $mode in
        visible) sed -i '/Device (TCSD)/,$s/_STA, Zero/_STA, 0x0F/' test.asl ;;
        disabled) sed -i '/Device (TCSD)/,$s/_STA, Zero/_STA, 0x08/' test.asl ;;
        atmel) sed -i '/Device (TCSE)/,/Device (TCSC)/s/_STA, Zero/_STA, 0x0F/' test.asl ;;
        alternate-focal) sed -i '/Device (TCSC)/,/Device (TCSD)/s/_STA, Zero/_STA, 0x0F/' test.asl ;;
        absent) sed -i 's/FTSC1000/FTSC9999/' test.asl ;;
        wrong-parent) sed -i 's/Device (TCSD)/} Device (OTH0) { Name (_HID, "LATX0002") Device (TCSD)/' test.asl ;;
        wrong-model) model=Mipad20 ;;
    esac
    iasl -ve test.asl > "$out/$mode.iasl"
    if [[ $mode == hidden || $mode == atmel ]]; then
        python3 -IB "$here/resources.py" test.aml
    fi
    echo "$mode" > root/mode
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    log=$out/$mode.log
    echo "Testing $mode"
    timeout 75s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-I2C-TEST \
        -smbios "type=1,manufacturer=Xiaomi Inc,product=$model" -smbios type=2,product=LATTE-I2C-QEMU \
        -acpitable file=test.aml -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if (( arch )); then
        sed -Ei 's/^\[ *[CT][0-9]+\] (FIXTURE_)/\1/' "$log"
        if [[ $mode == hidden ]]; then grep -Fxq ARCH_MODULES=loaded "$log"; fi
    fi
    if ! grep -Fxq "TOUCH_PASS=$mode" "$log" ||
        grep -Eq 'TOUCH_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:' "$log"; then
        tail -40 "$log"
        exit 1
    fi
    if [[ $mode == hidden ]]; then
        for line in FIXTURE_RESET=1 FIXTURE_IRQ=level-low FTSC_FRAME=1,1234,2345,0 FTSC_FRAME=0,-1,-1,-1; do
            [[ $(grep -Fxc "$line" "$log") == 2 ]]
        done
        grep -Fxq TOUCH_CLEANUP=unload,reload,controller-unbind "$log"
    elif grep -Eq 'FIXTURE_RESET|FTSC_FRAME|FIXTURE_IRQ' "$log"; then
        exit 1
    fi
    grep -E '^(TOUCH_|FTSC_FRAME|FIXTURE_(RESET|IRQ))' "$log" >> "$out/result.txt"
done
cat "$out/result.txt"
