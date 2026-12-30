#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Test a real evdev reader and systemd-udevd in guests, never on the host.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && ( $# == 4 || $# == 6 ) ]] || {
    echo 'usage: bash test-vm.sh ML1_ZIP ML2_ZIP LPAT31_TAR_ZST NEW_OUTPUT [MAP1_ZIP ARCH_PKG]' >&2
    exit 2
}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
sh -n "$here/navkeys.sh"
sh -n "$here/guest.sh"
mkdir -- "$4"
out=$(realpath -e -- "$4")
work=$(mktemp -d -t latte-nav.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cp --reflink=auto -- "$1" "$work/ml1.zip"
cp --reflink=auto -- "$2" "$work/ml2.zip"
cp --reflink=auto -- "$3" "$work/lpat31.tar.zst"
extra=0
if (( $# == 6 )); then
    extra=1
    cp --reflink=auto -- "$5" "$work/map1.zip"
    cp --reflink=auto -- "$6" "$work/linux.pkg.tar.zst"
fi
cd "$work"
sha256sum -c - <<'SHA'
6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c  ml1.zip
e7fd4e4c252bceb7881e2d2bd9923ad4683d871cf7600fbc9ca0ca6d8770df0d  ml2.zip
6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1  lpat31.tar.zst
SHA
python3 -IB - <<'PY'
import zipfile

for image, path in [('ml1', 'arch/slot/vmlinuz'), ('ml2', 'vm/slot/vmlinuz')]:
    with zipfile.ZipFile(image + '.zip') as z, open(image, 'xb') as f:
        f.write(z.read(path))
PY
tar --zstd -xOf lpat31.tar.zst ./var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/vmlinuz > lpat31
sha256sum -c - <<'SHA'
358e6413736bbbcf8f44c1a750b433605e042047c2bcf6408209d3a02621673d  ml1
37a3c98f6c9259265d0f5c839bf2224a0493a0f2fef10848a17bba5382a2f069  ml2
b6dc61cae805acc46396af2bd718bd5cd95eafd48535aad9738ae4c0a3369bca  lpat31
SHA

mkdir -p root/{dev,proc,sys,run,tmp,bin,usr/bin,etc/udev/rules.d,usr/lib/systemd,usr/lib/udev/{hwdb.d,rules.d}}
if (( extra )); then
    sha256sum -c - <<'SHA'
910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9  map1.zip
a26197d0d41e819ac89554e80f9383137c5e7e8441145ac5bd81e28d14beec82  linux.pkg.tar.zst
SHA
    python3 -IB -c 'import zipfile; open("map1","xb").write(zipfile.ZipFile("map1.zip").read("vm/slot/vmlinuz"))'
    base=usr/lib/modules/7.3.11-arch1-2
    tar --zstd -xf linux.pkg.tar.zst "$base/vmlinuz" "$base/kernel/drivers/hid/"{uhid,hid-multitouch}.ko.zst
    cp "$base/vmlinuz" arch
    sha256sum -c - <<SHA
4c0ffbea2b94335236f6c7f2cd9ecfbb584efa155f9b3b79951b038cf70458c5  map1
9a11541559fae300004c654b53be8e4ce95555870b36f5068267eb94cad45d19  arch
82c23268287f7f7f5cd97c020d633f2695f402185c836368088f8c4fefe2d49d  $base/kernel/drivers/hid/uhid.ko.zst
75d7c76638dc0ff48cdecc80fd067def821d35a647a79b2b26ace92c21eba22d  $base/kernel/drivers/hid/hid-multitouch.ko.zst
SHA
fi
install -m755 "$(command -v busybox)" root/bin/busybox
ln -s ../../bin/busybox root/usr/bin/uname
# Arch ships udevadm and systemd-udevd as the same executable.
udev=$(command -v udevadm)
cmp "$udev" /usr/lib/systemd/systemd-udevd
install -m755 "$udev" root/bin/udevadm
ln -s ../../../bin/udevadm root/usr/lib/systemd/systemd-udevd
env -u LD_LIBRARY_PATH ldd "$udev" > deps
if grep -F 'not found' deps; then exit 1; fi
while read -r lib; do
    install -Dm755 "$lib" "root$lib"
done < <(awk '$2 == "=>" && $3 ~ /^\// {print $3} $1 ~ /^\// {print $1}' deps)
test -x root/lib64/ld-linux-x86-64.so.2
install -m644 /usr/lib/udev/hwdb.d/60-keyboard.hwdb root/usr/lib/udev/hwdb.d/
systemd-hwdb --root="$PWD/root" --strict update
rules=root/usr/lib/udev/rules.d
install -m644 /usr/lib/udev/rules.d/60-evdev.rules "$rules/"
install -m644 "$here/../../../device_files/61-mipad2-navkeys-72.rules" "$rules/"
mkdir root/source
install -m644 "$here"/{61-mipad2-navkeys-74.rules,navkeys.sh} root/source/
install -m755 "$(command -v systemd-hwdb)" root/usr/bin/systemd-hwdb
udevadm verify root/source/61-mipad2-navkeys-74.rules
install -m755 "$here/guest.sh" root/init
gcc -std=gnu11 -Wall -Wextra -Werror -static -march=x86-64 -O2 "$here/keys.c" -o root/keys
sha256sum ml1 ml2 lpat31 "$rules"/* root/source/* root/usr/lib/udev/hwdb.d/* > "$out/tested.sha256"
udevadm --version > "$out/systemd-version"

firm=${OVMF_DIR:-/usr/share/edk2/x64}
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
cat > raw <<'RAW'
BEZEL_16=125,31,-125,-31
BEZEL_29=29,1,-29,-1
BEZEL_2a=14,-14
RAW
cat > mapped <<'MAPPED'
BEZEL_16=139,-139
BEZEL_29=125,-125
BEZEL_2a=158,-158
MAPPED
boot() {
    local image=$1 model=$2 rule=$3 log="$out/$1-$2.log"
    local kernel=$image
    if [[ $image == baseline ]]; then kernel=ml2; fi
    if [[ $image == only74 ]]; then kernel=lpat31; fi
    local release="7.4.0-mipad2-$kernel"
    if [[ $kernel == arch ]]; then release=7.3.11-arch1-2; fi
    if [[ $kernel == lpat31 ]]; then release=7.2.15-mipad2-integrated-lpat31; fi
    echo "$image-$model" > root/latte-nav-guest
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$firm/OVMF_VARS.4m.fd" vars.fd
    timeout 100s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -m 1024 -smp 1 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot \
        -smbios "type=1,manufacturer=Xiaomi Inc,product=$model" \
        -drive "if=pflash,format=raw,readonly=on,file=$firm/OVMF_CODE.4m.fd" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$kernel" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=5' </dev/null 2>&1 | tr -d '\r' > "$log"
    if grep -E 'NAV_FAIL|Kernel panic|Oops:|BUG:|WARNING: CPU:' "$log" ||
       ! grep -Fxq "NAV_PASS=$image-$model" "$log"; then
        tail -25 "$log"
        exit 1
    fi
    {
        echo "NAV_RELEASE=$release"
        echo BEZEL_STAGE=0
        cat raw
        if [[ $rule != none ]]; then echo "MIPAD2_NAVKEYS_$rule=1"; fi
        echo BEZEL_STAGE=1
        if [[ $rule != none ]]; then cat mapped; else cat raw; fi
        echo "NAV_PASS=$image-$model"
    } > expected
    grep -E '^(NAV_|BEZEL_|MIPAD2_NAVKEYS_)' "$log" > observed
    diff -u expected observed
    tee -a "$out/result.txt" < observed
}
boot baseline Mipad2 none
boot ml2 Mipad2 74
boot ml1 Mipad2 74
boot lpat31 Mipad2 72
boot ml2 Mipad20 none
boot only74 Mipad2 none

if (( extra )); then
    boot map1 Mipad2 74
    boot map1 Mipad20 none
    for module in uhid hid-multitouch; do
        zstd -dc "$base/kernel/drivers/hid/$module.ko.zst" > "root/$module.ko"
    done
    sha256sum map1 arch root/*.ko >> "$out/tested.sha256"
    boot arch Mipad2 74
    boot arch Mipad20 none
fi
