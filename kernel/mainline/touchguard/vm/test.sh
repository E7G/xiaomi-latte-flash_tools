#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Reuse gauge/enum/build.sh's stock VM. Never load a module on the host.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
here=$(dirname "$(realpath -e "$0")")
main=$(realpath -e "$here/../..")
pair=$(realpath -e "$1")
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
python3 -IB "$here/../recipe.py" recipe > "$out/derive.log"
python3 -IB "$main/audio/recipe.py" parent >> "$out/derive.log"
f=drivers/platform/x86/x86-android-tablets
h=include/linux/platform_data/x86/cht-rt5659.h
mkdir -p "$f" root/{bin,proc,dev,sys} fixture
cp "$pair/linux-7.4/$f/"{*.c,*.h,Makefile} "$f/"
cp "$pair/linux-7.4/$f/../serdev_helpers.h" .
git apply --no-index --whitespace=nowarn --include="$f/*" --include="$h" recipe/patches/01-tablet.patch
for kind in base tg2; do
    manifest=parent/patched.sha256
    if [[ $kind == tg2 ]]; then
        git apply --no-index recipe/08-shared-touch.patch
        manifest=recipe/patched.sha256
    fi
    grep -E "  ($f/|$h)" "$manifest" | sha256sum -c -
    cp -r "$f" "$kind"
    cp -r include "$kind/"
    echo 'ccflags-y += -I$(src)/include' >> "$kind/Makefile"
    make -s -C "$pair/build" M="$work/$kind" W=1 -j2 modules
done
sed 's/{ "LATX0002" }/{ "LATX0004" }, { "LATX0002" }/' "$main/gauge/enum/enum.c" > fixture/enum.c
cp "$main/gauge/vm/sim.h" "$main/touch/vm/latte-mock.c" fixture/
(cd fixture; git apply --no-index "$here/mock.patch")
echo 'obj-m := enum.o latte-mock.o' > fixture/Makefile
make -s -C "$pair/build" M="$work/fixture" W=1 -j2 modules
cp fixture/*.ko "$pair/build/drivers/leds/led-class.ko" root/
gcc -O2 -static -Wall -Wextra -Werror "$main/touch/vm/reader.c" -o root/reader
gcc -O2 -static -Wall -Wextra -Werror "$main/navkeys/i2c/keys.c" -o root/keys
install -m755 "$here/guest.sh" root/init
install -m755 "$(command -v busybox)" root/bin/busybox
touch root/latte-touch-guest
sha256sum "$pair"/{stock,build/.config} {base,tg2}/*.ko root/*.ko root/{reader,keys} > "$out/inputs.sha256"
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
for trial in base:hidden base:atmel tg2:hidden tg2:atmel tg2:busy4a tg2:busy4b tg2:missing tg2:focal; do
    kind=${trial%:*}
    mode=${trial#*:}
    log=$out/$kind-$mode.log
    echo "$kind $mode" > root/case
    cp "$kind/x86-android-tablets.ko" root/
    cp "$here/test.asl" case.asl
    case "$mode" in
        atmel) sed -i '/Device (TCSE)/,/Name (_STA,/s/_STA, Zero/_STA, 0x0F/' case.asl ;;
        focal) sed -i '/Device (TCSC)/,/Name (_STA,/s/_STA, Zero/_STA, 0x0F/' case.asl ;;
        missing) sed -i '/Device (GPO1)/s/_UID, 2/_UID, 9/' case.asl ;;
    esac
    iasl case.asl > "$out/$kind-$mode.asl.log"
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    timeout 100s qemu-system-x86_64 "${args[@]}" -acpitable file=case.aml -machine q35,accel=tcg \
        -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on -smp 1 -m 1024 \
        -nodefaults -display none -serial stdio -monitor none -nic none -no-reboot \
        -smbios type=0,vendor=LATTE-GAUGE-TEST -smbios "type=1,manufacturer=Xiaomi Inc,product=Mipad2" \
        -smbios type=2,product=LATTE-GAUGE-QEMU \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$pair/stock" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if grep -E 'BUG:|WARNING:|Oops:|Kernel panic|TEST_FAIL|Call Trace:' "$log"; then exit 1; fi
    grep -Fx "BOARD_PASS=$kind,$mode" "$log"
    grep -E '^(BOARD_|FTSC_FRAME|BEZEL_)' "$log" >> "$out/result.txt"
done
echo "c07acabc2a7e2ce03ea1524d564b0b92841ef3d53e27b51288bcb0cb92bed37e  $out/result.txt" | sha256sum -c -
