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
    . "$here/../../touch/vm/arch.sh"
    bsdtar -xOf "$packages/linux-$pkgver" "usr/lib/modules/$version/kernel/drivers/video/backlight/lp855x_bl.ko.zst" > root/lp855x_bl.ko.zst
else
    version=7.4.0
    k=$packages
    image=$k/arch/x86/boot/bzImage
    mkdir -p root/lib/modules/7.4.0
    touch root/lib/modules/7.4.0/modules.dep
fi
[[ $(cat "$k/include/config/kernel.release") == "$version" ]]
bash "$here/../build.sh" module "$k"
cp module/latte-bl.ko root/
cp "$here"/{latte-panel.c,Makefile} fixture/
make -s -C "$k" M="$work/fixture" W=1 modules
cp fixture/latte-panel.ko root/
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
cp "$here"/../{check,try}.sh root/
for app in sh cat awk readlink uname id dirname insmod rmmod modprobe modinfo sleep; do ln -s busybox "root/bin/$app"; done
if (( arch )); then stage_arch; fi
# Joint test: both clients in one guest, on separate ACPI controllers.
touchdir="$here/../../touch"
bash "$touchdir/build.sh" touch-module "$k"
cp touch-module/latte-touch.ko root/
mkdir mock root/touch
cp "$touchdir"/vm/{Makefile,latte-mock.c,test.asl} mock/
make -s -C "$k" M="$work/mock" W=1 modules
cp mock/latte-mock.ko root/
cp "$touchdir"/{check,try}.sh root/touch/
gcc -O2 -Wall -Wextra -Werror -static -o root/reader "$touchdir/vm/reader.c"
iasl -ve mock/test.asl > "$out/touch.iasl"
touch root/latte-panel-guest
cp "$k/.config" "$out/test.config"
sha256sum root/reader root/*.ko* > "$out/SHA256SUMS"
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
for mode in visible android hidden address uid path cpu model pwm off disabled read-error native joint; do
    cpu=76
    board=PANEL
    extra=()
    model=Mipad2
    cp "$here/panel.asl" panel.asl
    case "$mode" in
        joint)
            board=I2C
            extra=(-acpitable file=mock/test.aml)
            touch root/latte-touch-guest ;;
        native) sed -i '/Device (BL02)/,$s/_CID, "LP855600"/_CID, "XMCC0001"/' panel.asl ;;
        android) sed -i -e 's/_STA, 0x0F/_STA, 0/' -e 's/_STA, Zero/_STA, 0x0F/' panel.asl ;;
        hidden) sed -i 's/_STA, 0x0F/_STA, Zero/' panel.asl ;;
        address) sed -i 's/0x002C/0x002D/g' panel.asl ;;
        uid) sed -i 's/_UID, 2/_UID, 3/' panel.asl ;;
        path) sed -i 's/BL02/BL03/' panel.asl ;;
        cpu) cpu=55 ;;
        model) model=Mipad20 ;;
    esac
    iasl -ve panel.asl > "$out/$mode.iasl"
    echo "$mode" > root/mode
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    log=$out/$mode.log
    echo "Testing $mode"
    timeout 75s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu "Westmere,family=6,model=$cpu,stepping=3,movbe=on,rdrand=on" -smp 1 -m 1024 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot -smbios "type=0,vendor=LATTE-$board-TEST" \
        -smbios "type=1,manufacturer=Xiaomi Inc,product=$model" -smbios "type=2,product=LATTE-$board-QEMU" \
        -acpitable file=panel.aml "${extra[@]}" -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if ! grep -Fxq "PANEL_PASS=$mode" "$log" ||
       grep -Eq 'PANEL_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:|ACPI (BIOS )?Error' "$log"; then
        tail -40 "$log"
        exit 1
    fi
    if [[ $mode == joint ]]; then
        for line in FTSC_FRAME=1,1234,2345,0 FTSC_FRAME=1,1334,2445,1; do
            [[ $(grep -Fxc "$line" "$log") == 1 ]]
        done
        [[ $(grep -Fxc 'FTSC_FRAME=0,-1,-1,-1' "$log") == 2 ]]
    fi
    grep '^PANEL_' "$log" >> "$out/result.txt"
done
cat "$out/result.txt"
