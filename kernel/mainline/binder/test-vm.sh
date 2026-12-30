#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# No host devices or networks. Use the same Binder IPC probe across all three kernels.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ $EUID != 0 && $# == 3 ]] || { echo 'Usage: bash test-vm.sh ml2|ml1|lpat31 INPUT NEW_RESULTS' >&2; exit 2; }
# Arch edk2-ovmf and Ubuntu ovmf use different roots and naming schemes.
# Never silently override an explicit SDK selection or mix the two pairs.
firm=${OVMF_DIR:-/usr/share/edk2/x64}
if [[ -z ${OVMF_DIR:-} && ! -f $firm/OVMF_CODE.4m.fd ]]; then
    firm=/usr/share/OVMF
fi
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
if [[ ! -f $code ]]; then
    code=$firm/OVMF_CODE_4M.fd
    vars=$firm/OVMF_VARS_4M.fd
fi
for file in "$code" "$vars"; do
    [[ -s $file && -r $file ]] || { echo "Missing UEFI firmware: $file" >&2; exit 2; }
done
mode=$1
input=$(realpath -e "$2")
mkdir -- "$3"
out=$(realpath -e "$3")
temp=$(mktemp -d -t latte-binder.XXXXXXXX)
trap 'rm -rf -- "$temp"' EXIT
cd "$temp"
mkdir -p root/{bin,dev,proc,sys}
install -m755 "$(command -v busybox)" root/bin/busybox
gcc -std=gnu11 -O2 -static -march=x86-64 -Wall -Wextra -Werror "$here/ipc.c" -o root/ipc
case "$mode" in
lpat31)
    rel=7.2.15-mipad2-integrated-lpat31
    echo "6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1  $input" | sha256sum -c -
    tar --zstd -xOf "$input" "./var/lib/mipad2-kernel/$rel/vmlinuz" > vmlinuz
    echo 'b6dc61cae805acc46396af2bd718bd5cd95eafd48535aad9738ae4c0a3369bca  vmlinuz' | sha256sum -c -
    ;;
ml1)
    rel=7.4.0-mipad2-ml1
    cp "$input" vmlinuz
    echo '358e6413736bbbcf8f44c1a750b433605e042047c2bcf6408209d3a02621673d  vmlinuz' | sha256sum -c -
    ;;
ml2)
    rel=7.4.0-mipad2-ml2
    python3 -I -B "$here/recipe.py" recipe
    (cd "$input"; sha256sum -c SHA256SUMS)
    cmp recipe/SHA256SUMS "$input/recipe.sha256"
    cmp recipe/patched.sha256 "$input/patched.sha256"
    sh recipe/tools/config.sh "$input/config-$rel" mainline-7.4 > "$out/audit.log"
    cmp "$out/audit.log" "$input/config-audit.log"
    python3 -I -B recipe/arch/test-pair.py "$input"
    cp "$input/vmlinuz-$rel" vmlinuz
    mkdir modules
    tar --zstd --no-same-owner --no-same-permissions -xf "$input/modules-$rel.tar.zst" -C modules
    python3 -I -B recipe/tools/modules.py "modules/lib/modules/$rel" "$input/module-cert.der" "$rel" > "$out/modules.json"
    cmp "$out/modules.json" "$input/modules.json"
    depmod -b "$PWD/modules" "$rel"
    python3 -I -B recipe/arch/test-pci.py "$PWD/modules"
    for mod in veth brcmutil cfg80211 brcmfmac; do
        path=$(find "modules/lib/modules/$rel/kernel" -name "$mod.ko.zst")
        zstd -dc "$path" > "root/$mod.ko"
    done
    (cd "$input"; sha256sum "modules-$rel.tar.zst" "config-$rel" module-cert.der) > "$out/pair.sha256"
    ;;
*) exit 2 ;;
esac
echo "$rel" > root/ml2-guest
cat > root/init <<'GUEST'
#!/bin/busybox sh
set -eu
bb=/bin/busybox
trap 'echo "LATTE_IPC_FAIL=$?"; "$bb" poweroff -f' EXIT
"$bb" mount -t proc proc /proc
"$bb" mount -t sysfs sysfs /sys
"$bb" mount -t devtmpfs devtmpfs /dev
test -d /sys/firmware/efi
read -r rel < /ml2-guest
test "$("$bb" uname -r)" = "$rel"
test "$("$bb" cat /sys/module/module/parameters/sig_enforce)" = Y
"$bb" grep -q '^flags[[:space:]]*:' /proc/cpuinfo
if "$bb" grep -Eq '(^|[[:space:]])(avx|avx2|bmi1|bmi2)([[:space:]]|$)' /proc/cpuinfo; then exit 1; fi
echo "LATTE_IPC_GUEST=$rel"
case "$rel" in
7.4.0-mipad2-ml2)
    for mod in veth brcmutil cfg80211 brcmfmac; do
        "$bb" insmod "/$mod.ko"
        test -d "/sys/module/$mod"
        echo "LATTE_IPC_MODULE=$mod"
    done
    /ipc ;;
7.2.15-mipad2-integrated-lpat31) /ipc ;;
7.4.0-mipad2-ml1)
    if "$bb" grep -Eq '[[:space:]]binder$' /proc/filesystems; then exit 1; fi
    if /ipc; then exit 1; fi
    echo ML1_NO_BINDERFS ;;
*) exit 1 ;;
esac
echo "LATTE_IPC_END=$rel"
trap - EXIT
"$bb" poweroff -f
GUEST
chmod 755 root/init
(cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1) > ramdisk.gz
sha256sum vmlinuz root/ipc ramdisk.gz > "$out/tested.sha256"
cp "$vars" vars.fd
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
timeout 180s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
    -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on,avx=off,avx2=off,bmi1=off,bmi2=off \
    -smp 2 -m 1408 -nodefaults -display none -serial stdio -monitor none -nic none -no-reboot \
    -drive "if=pflash,format=raw,readonly=on,file=$code" -drive if=pflash,format=raw,file=vars.fd \
    -kernel vmlinuz -initrd ramdisk.gz -append 'console=ttyS0,115200 panic=1 loglevel=5 module.sig_enforce=1' \
    < /dev/null > "$out/qemu.log" 2>&1
tr -d '\r' < "$out/qemu.log" > "$out/guest.txt"
if grep -E 'Kernel panic|BUG:|Oops:|LATTE_IPC_FAIL|invalid module format' "$out/guest.txt"; then exit 1; fi
{
    echo "LATTE_IPC_GUEST=$rel"
    if [[ $mode == ml2 ]]; then
        for mod in veth brcmutil cfg80211 brcmfmac; do echo "LATTE_IPC_MODULE=$mod"; done
    fi
    if [[ $mode == ml1 ]]; then
        echo ML1_NO_BINDERFS
    else
        for node in binder hwbinder vndbinder; do echo "ML2_BINDER_V8 $node anbox-$node"; done
        echo ML2_BINDER_IPC_ROUNDTRIP_OK
    fi
    echo "LATTE_IPC_END=$rel"
} > expected
if [[ $mode == ml1 ]]; then
    grep -Fq 'mount("binder", "/binder", "binder", 0, NULL) == 0 (errno=19)' "$out/guest.txt"
fi
grep -E '^(LATTE_IPC_|ML[12]_)' "$out/guest.txt" > observed
diff -u expected observed
cat observed | tee "$out/result.txt"
