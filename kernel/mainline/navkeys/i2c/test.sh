#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Use the unmodified upstream or packaged Arch kernel. No host device access.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $(uname -m) == x86_64 ]]
arch=0
if [[ $# == 3 && $1 == --arch ]]; then arch=1; shift; fi
[[ $# == 2 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
touchdir=$(realpath -e "$here/../touch")
packages=$(realpath -e "$1")
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
. "$here/stage-udev.sh"
mkdir fixture
for app in sh cat awk readlink uname id dirname insmod rmmod modprobe modinfo sleep chmod grep ln mktemp rm sha256sum; do
    ln -s busybox "root/bin/$app"
done
if (( arch )); then
    . "$touchdir/vm/arch.sh"
    stage_arch
else
    version=7.4.0
    k=$packages
    image=$k/arch/x86/boot/bzImage
    mkdir -p root/lib/modules/7.4.0
    touch root/lib/modules/7.4.0/modules.dep
fi
[[ $(cat "$k/include/config/kernel.release") == "$version" ]]
bash "$touchdir/build.sh" module "$k"
cp module/latte-touch.ko root/
cp "$touchdir"/vm/{latte-mock.c,Makefile,test.asl} fixture/
make -s -C "$k" M="$work/fixture" W=1 modules
cp fixture/latte-mock.ko root/
cp "$touchdir"/{check,try}.sh root/
install -m755 "$here/i2c/guest.sh" root/init
touch root/latte-touch-guest
gcc -std=gnu11 -Wall -Wextra -Werror -static -march=x86-64 -O2 "$here/i2c/keys.c" -o root/keys
gcc -std=gnu11 -Wall -Wextra -Werror -static -march=x86-64 -O2 "$touchdir/vm/reader.c" -o root/reader
iasl -ve fixture/test.asl > "$out/test.iasl"
cp "$k/.config" "$out/test.config"
udevadm --version > "$out/systemd-version"
sha256sum "$image" root/*.ko root/{keys,reader} fixture/test.aml "$rules"/* root/source/* root/usr/lib/udev/hwdb.d/* > "$out/inputs.sha256"
firm=${OVMF_DIR:-/usr/share/edk2/x64}
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
(cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
cp "$firm/OVMF_VARS.4m.fd" vars.fd
log=$out/guest.log
timeout 120s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
    -cpu Westmere,movbe=on,rdrand=on -smp 1 -m 1024 -nodefaults -display none \
    -serial stdio -monitor none -nic none -no-reboot -smbios type=0,vendor=LATTE-I2C-TEST \
    -smbios "type=1,manufacturer=Xiaomi Inc,product=Mipad2" -smbios type=2,product=LATTE-I2C-QEMU \
    -acpitable file=fixture/test.aml -drive "if=pflash,format=raw,readonly=on,file=$firm/OVMF_CODE.4m.fd" \
    -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
    -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
if ! grep -Fxq "NAV_I2C_RELEASE=$version" "$log" || ! grep -Fxq NAV_I2C_PASS "$log" ||
   grep -Eq 'NAV_I2C_FAIL|WARNING:|BUG:|Oops:|Kernel panic|Call Trace:' "$log"; then
    tail -32 "$log"
    exit 1
fi
grep -E '^(NAV_I2C_(PASS|SHARED_HID|STAGE)|BEZEL_|MIPAD2_NAVKEYS_|FTSC_FRAME)' "$log" > "$out/result.txt"
cat "$out/result.txt"
diff -u "$here/i2c/expected.txt" "$out/result.txt"
