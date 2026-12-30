#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Disposable build. Publish the package and evidence only, never the signing key.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
[[ $EUID != 0 && $# == 1 ]] || { echo 'Usage: bash container.sh NEW_RESULTS (ordinary user)' >&2; exit 2; }
out=$(realpath -m "$1")
[[ ! -e $1 && ! -L $1 && -d $(dirname "$out") ]]
jobs=${JOBS:-4}
[[ $jobs =~ ^[1-9][0-9]*$ ]]
busybox=$(realpath -e "$(command -v busybox)")
elf=$(readelf -l "$busybox")
[[ $elf != *INTERP* ]] || { echo 'Need static busybox' >&2; exit 2; }
image=docker.io/library/archlinux:base-devel-20261122.0.629543@sha256:949ecb1661609ab7e8f6854ba03efd62792e7a796313738e94b040c095c20d91
snapshot=2026/12/12
tmp=$(mktemp -d -t ml2-inputs.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
lp=$tmp/lpat31.tar.zst
if [[ -n ${LPAT31_ARCHIVE:-} ]]; then
    cp -- "$LPAT31_ARCHIVE" "$lp"
else
    curl -fLsS --retry 3 -o "$lp" https://github.com/E7G/linux_latte/releases/download/mipad2-7.2.15-lpat31-cloud-fallback-20261209/mipad2-72-lpat31.tar.zst
fi
echo "6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1  $lp" | sha256sum -c -
chmod 644 "$lp"
mkdir "$out"
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$root,dst=/mainline,readonly" \
    --mount "type=bind,src=$lp,dst=/lpat31.tar.zst,readonly" \
    --mount "type=bind,src=$busybox,dst=/usr/local/bin/busybox,readonly" \
    --mount "type=bind,src=$out,dst=/result" \
    -e "SNAPSHOT=$snapshot" -e "SDK=$image" -e "OWNER=$(id -u):$(id -g)" -e "JOBS=$jobs" \
    "$image" bash -euo pipefail -c '
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        pacman -Syu --noconfirm --needed base-devel git bc cpio curl clang llvm lld compiler-rt libelf \
            rust rust-src rust-bindgen python kmod openssl zstd systemd mkinitcpio mkinitcpio-busybox \
            btrfs-progs qemu-system-x86 qemu-system-x86-firmware edk2-ovmf grub mtools dosfstools gptfdisk
        # Fail before compiling if the snapshot changed its firmware layout.
        export OVMF_DIR=/usr/share/edk2/x64
        for part in CODE VARS; do
            test -s "$OVMF_DIR/OVMF_${part}.4m.fd" || { echo "Missing Arch OVMF $part" >&2; exit 2; }
        done
        useradd -m builder
        cd /home/builder
        runuser -u builder -- env HOME=/home/builder WORK=/home/builder/work JOBS="$JOBS" bash /mainline/binder/build.sh
        pkg=(work/binder/package.*)
        sym=(work/binder/out-*/Module.symvers)
        [[ ${#pkg[@]} == 1 && ${#sym[@]} == 1 ]]
        runuser -u builder -- env OVMF_DIR="$OVMF_DIR" PATH=/usr/local/bin:/usr/bin bash /mainline/binder/qualify.sh "$pkg" "$sym" /lpat31.tar.zst vm
        cp -r -- "$pkg/artifacts" vm /result/
        cp -- "$sym" /result/
        pacman -Q | LC_ALL=C sort > /result/sdk-packages.txt
        printf "image=%s\narchive=%s\n" "$SDK" "$SNAPSHOT" > /result/sdk-pins.txt
        sha256sum /usr/local/bin/busybox > /result/busybox.sha256
        chown -R --no-dereference "$OWNER" /result
    '
