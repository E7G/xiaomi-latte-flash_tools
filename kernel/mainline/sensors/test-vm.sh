#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Compare real IIO sysfs and systemd rule processing, not a text mock.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 ]] || {
    echo 'usage: bash test-vm.sh TEST_IMAGE_DIR ML2_ZIP NEW_OUTPUT' >&2
    exit 2
}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
pair=$(realpath -e -- "$1")
zip=$(realpath -e -- "$2")
mkdir -- "$3"
out=$(realpath -e -- "$3")
work=$(mktemp -d -t latte-iio.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
echo "e7fd4e4c252bceb7881e2d2bd9923ad4683d871cf7600fbc9ca0ca6d8770df0d  $zip" | sha256sum -c -
python3 -IB - "$zip" <<'PY'
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as z, open("ml2", "xb") as f:
    f.write(z.read("artifacts/vmlinuz-7.4.0-mipad2-ml2"))
PY
echo '37a3c98f6c9259265d0f5c839bf2224a0493a0f2fef10848a17bba5382a2f069  ml2' | sha256sum -c -
cp "$pair"/{stock,compass,test.config,SHA256SUMS} .
sha256sum --strict -c SHA256SUMS
if cmp -s stock compass; then echo 'Identical test images' >&2; exit 1; fi
sha256sum stock compass ml2 > "$out/images.sha256"

# Only stage the host's udevadm program, its runtime linker and libraries.
# Do not include the host's rules, devices, /run database or any credentials.
mkdir -p root/{dev,proc,sys,run,tmp,bin,usr/bin,etc/udev/rules.d}
udev=$(command -v udevadm)
install -m755 "$udev" root/usr/bin/udevadm
env -u LD_LIBRARY_PATH ldd "$udev" > deps
if grep -F 'not found' deps; then exit 1; fi
while read -r lib; do
    install -Dm755 "$lib" "root$lib"
done < <(awk '$2 == "=>" && $3 ~ /^\// {print $3} $1 ~ /^\// {print $1}' deps)
test -x root/lib64/ld-linux-x86-64.so.2
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/guest.sh" root/init
mkdir root/source
install -m644 "$here"/{78-mipad2-accel.rules,accel.sh} root/source/
udevadm verify root/source/78-mipad2-accel.rules
# A pre-existing value must win over the fallback.
echo 'ACTION=="change", SUBSYSTEM=="iio", ENV{ACCEL_MOUNT_MATRIX}="0,1,0;1,0,0;0,0,1"' \
    > root/etc/udev/rules.d/60-existing.rules
gcc -std=gnu11 -Wall -Wextra -Werror -static -march=x86-64 -O2 "$here/hub.c" -o root/hub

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
boot() {
    local mode=$1 product=$2 vendor=$3 model=$4 image=stock
    local log="$out/$1-$2.log"
    if [[ $mode == ml2 || $mode == compass ]]; then image=$mode; fi
    echo "$mode $product" > root/latte-iio-guest
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    timeout 120s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -m 1024 -smp 1 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot \
        -smbios "type=1,manufacturer=$vendor,product=$model" \
        -drive "if=pflash,format=raw,readonly=on,file=$code" -drive if=pflash,format=raw,file=vars.fd \
        -kernel "$image" -initrd rd.gz -append 'console=ttyS0,115200 panic=1 loglevel=5' \
        </dev/null 2>&1 | tr -d '\r' > "$log"
    if grep -E 'IIO_FAILURE|Kernel panic|Oops:|BUG:|WARNING: CPU:' "$log" ||
       ! grep -Fxq "IIO_PASS=$mode:$product" "$log"; then
        tail -30 "$log"
        exit 1
    fi
    local rel=7.4.0
    if [[ $mode == ml2 ]]; then rel+=-mipad2-ml2; fi
    grep -Fxq "IIO_SETUP=$mode:$product" "$log"
    grep -Fxq "IIO_BEGIN=$mode:$product:$rel" "$log"
    diff -u <(printf '%s\n' accel_3d als gravity gyro_3d magn_3d) \
        <(sed -n 's/^IIO_DEVICE=\([^:]*\):.*/\1/p' "$log" | sort)
    grep '^IIO_' "$log" | tee -a "$out/result.txt"
}
boot stock 1 'Xiaomi Inc' Mipad2
boot compass 1 'Xiaomi Inc' Mipad2
boot stock 2 'Xiaomi Inc' Mipad2
boot other-hub 3 'Xiaomi Inc' Mipad2
boot other-model 1 'Xiaomi Inc' Mipad20
boot other-vendor 1 'Xiaomi Inc.' Mipad2
boot ml2 1 'Xiaomi Inc' Mipad2
boot ml2 2 'Xiaomi Inc' Mipad2
