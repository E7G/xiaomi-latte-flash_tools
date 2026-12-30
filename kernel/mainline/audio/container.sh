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
mkdir "$out"
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$root,dst=/mainline,readonly" \
    --mount "type=bind,src=$busybox,dst=/usr/local/bin/busybox,readonly" \
    --mount "type=bind,src=$out,dst=/result" \
    -e "SNAPSHOT=$snapshot" -e "SDK=$image" -e "OWNER=$(id -u):$(id -g)" -e "JOBS=$jobs" \
    "$image" bash -euo pipefail -c '
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        pacman -Syu --noconfirm --needed base-devel git bc acpica alsa-lib pkgconf cpio curl clang llvm lld compiler-rt libelf \
            rust rust-src rust-bindgen python kmod openssl zstd systemd mkinitcpio mkinitcpio-busybox \
            btrfs-progs qemu-system-x86 qemu-system-x86-firmware edk2-ovmf grub mtools dosfstools gptfdisk
        # Fail before compiling if the snapshot changed its firmware layout.
        export OVMF_DIR=/usr/share/edk2/x64
        for part in CODE VARS; do
            test -s "$OVMF_DIR/OVMF_${part}.4m.fd" || { echo "Missing Arch OVMF $part" >&2; exit 2; }
        done
        useradd -m builder
        cd /home/builder
        runuser -u builder -- env HOME=/home/builder PATH=/usr/local/bin:/usr/bin OVMF_DIR="$OVMF_DIR" \
            JOBS="$JOBS" bash /mainline/audio/build.sh aud1
        runuser -u builder -- env HOME=/home/builder python3 -IB /mainline/audio/regress.py aud1/work/src-* aud1/results/regression
        pkg=(aud1/work/package.*/artifacts)
        [[ ${#pkg[@]} == 1 && -d "${pkg[0]}" ]]
        cp -r -- "${pkg[0]}" aud1/results /result/
        cp -- aud1/work/out-*/Module.symvers /result/
        pacman -Q | LC_ALL=C sort > /result/sdk-packages.txt
        printf "image=%s\narchive=%s\n" "$SDK" "$SNAPSHOT" > /result/sdk-pins.txt
        sha256sum /usr/local/bin/busybox > /result/busybox.sha256
        chown -R --no-dereference "$OWNER" /result
    '
