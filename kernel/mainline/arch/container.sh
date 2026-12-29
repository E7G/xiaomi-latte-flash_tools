#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Arch SDK matching the device-family replay archive. No privileged container,
# host devices, boot directories, workspace write access or container socket.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
art=$(realpath -e "${1:?ML1 artifacts directory}")
out=$(realpath -m "${2:?new output directory}")
[[ -d $art && ! -e $2 && ! -L $2 && -d $(dirname "$out") ]]
case "$out/" in /boot/*|/etc/*|/usr/*|/var/lib/mipad2-kernel/*) exit 2 ;; esac
image=docker.io/library/archlinux:base-devel-20261122.0.629543@sha256:949ecb1661609ab7e8f6854ba03efd62792e7a796313738e94b040c095c20d91
snapshot=2026/12/02
tmp=$(mktemp -d -t ml1-fallback.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
lp=$tmp/lpat31.tar.zst
if [[ -n ${LPAT31_ARCHIVE:-} ]]; then
    cp -- "$LPAT31_ARCHIVE" "$lp"
else
    curl -fLsS --retry 3 -o "$lp" https://github.com/E7G/linux_latte/releases/download/mipad2-7.2.15-lpat31-cloud-fallback-20261209/mipad2-72-lpat31.tar.zst
fi
echo "6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1  $lp" | sha256sum -c -
mkdir "$out"
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$root,dst=/mainline,readonly" \
    --mount "type=bind,src=$art,dst=/inputs,readonly" \
    --mount "type=bind,src=$lp,dst=/lpat31.tar.zst,readonly" \
    --mount "type=bind,src=$out,dst=/result" \
    -e "SNAPSHOT=$snapshot" -e "SDK=$image" -e "OWNER=$(id -u):$(id -g)" \
    "$image" bash -euo pipefail -c '
        trap "chown -R --no-dereference $OWNER /result" EXIT
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        pacman -Syu --noconfirm --needed base-devel systemd mkinitcpio mkinitcpio-busybox \
            python kmod openssl tar zstd btrfs-progs qemu-system-x86 qemu-system-x86-firmware \
            edk2-ovmf grub mtools dosfstools gptfdisk cpio
        bash /mainline/arch/ci.sh /inputs /lpat31.tar.zst /result
        pacman -Q | LC_ALL=C sort > /result/sdk-packages.txt
        printf "image=%s\narchive=%s\n" "$SDK" "$SNAPSHOT" > /result/sdk-pins.txt
    '
