#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Exercise the actual EFI kernel and signed modules without attaching a host disk.
set -euo pipefail
art=$(realpath -e "${1:?supply artifact directory}")
ev=${2:?supply a new evidence directory}
mkdir "$ev"
ev=$(realpath -e "$ev")
rel=7.4.0-mipad2-ml1
firm=${OVMF_DIR:-/usr/share/OVMF}
code=$firm/OVMF_CODE_4M.fd
vars=$firm/OVMF_VARS_4M.fd
if [[ -f $firm/OVMF_CODE.4m.fd ]]; then
    code=$firm/OVMF_CODE.4m.fd
    vars=$firm/OVMF_VARS.4m.fd
fi
[[ -r $code && -r $vars ]]
(cd "$art"; sha256sum -c SHA256SUMS)
tmp=$(mktemp -d -t latte74.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/initrd"/{bin,dev,proc,sys,mnt} "$tmp/filesystem"
install -m755 "$(command -v busybox)" "$tmp/initrd/bin/busybox"
for name in veth brcmutil cfg80211 brcmfmac; do
    tar --zstd -xOf "$art/modules-$rel.tar.zst" --wildcards \
        "lib/modules/$rel/kernel/*/$name.ko.zst" | zstd -dq > "$tmp/initrd/$name.ko"
    test -s "$tmp/initrd/$name.ko"
done
echo latte-mainline > "$tmp/filesystem/marker"
truncate -s 128M "$tmp/initrd/root.btrfs"
mkfs.btrfs -q -f -r "$tmp/filesystem" "$tmp/initrd/root.btrfs"
cat > "$tmp/initrd/init" <<'GUEST'
#!/bin/busybox sh
set -eu
bb=/bin/busybox
trap 'echo "LATTE_VM_FAILURE=$?"; "$bb" poweroff -f' EXIT
"$bb" mount -t proc proc /proc
"$bb" mount -t sysfs sysfs /sys
test -d /sys/firmware/efi
"$bb" grep -Eq '^flags[[:space:]]*:' /proc/cpuinfo
if "$bb" grep -Eq '(^|[[:space:]])(avx|avx2|bmi1|bmi2)([[:space:]]|$)' /proc/cpuinfo; then exit 1; fi
"$bb" mount -t devtmpfs devtmpfs /dev
"$bb" losetup /dev/loop0 /root.btrfs
"$bb" mount -t btrfs -o ro,rescue=nologreplay /dev/loop0 /mnt
read -r marker < /mnt/marker
test "$marker" = latte-mainline
for name in veth brcmutil cfg80211 brcmfmac; do
    "$bb" insmod "/$name.ko"
    test -d "/sys/module/$name"
    echo "LATTE_MODULE_OK $name"
done
echo "LATTE_EFI_BTRFS_OK $("$bb" uname -r)"
trap - EXIT
"$bb" poweroff -f
GUEST
chmod 755 "$tmp/initrd/init"
(cd "$tmp/initrd"; find . -print0 | cpio --quiet -0 -o -H newc | gzip -1) > "$tmp/initrd.cpio.gz"
cp "$vars" "$tmp/vars.fd"
qemu_args=()
if [[ -n ${QEMU_DATA:-} ]]; then qemu_args+=(-L "$QEMU_DATA"); fi
rc=0
timeout 210 qemu-system-x86_64 "${qemu_args[@]}" \
    -machine q35,accel=tcg \
    -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on,avx=off,avx2=off,bmi1=off,bmi2=off \
    -smp 2 -m 2048 -nodefaults -display none -serial stdio -monitor none \
    -nic none -no-reboot \
    -drive "if=pflash,format=raw,readonly=on,file=$code" \
    -drive "if=pflash,format=raw,file=$tmp/vars.fd" \
    -kernel "$art/vmlinuz-$rel" -initrd "$tmp/initrd.cpio.gz" \
    -append 'console=ttyS0,115200 panic=1 loglevel=6 module.sig_enforce=1' > "$ev/qemu.log" 2>&1 || rc=$?
tr -d '\r' < "$ev/qemu.log" > "$ev/guest.txt"
if ((rc)) || ! grep -Fx "LATTE_EFI_BTRFS_OK $rel" "$ev/guest.txt"; then
    tail -40 "$ev/guest.txt" >&2
    exit 1
fi
(cd "$art"; sha256sum "vmlinuz-$rel" "modules-$rel.tar.zst") > "$ev/tested.sha256"
