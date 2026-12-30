#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Use the pinned build environment without compiling another kernel.
set -euo pipefail
[[ $# == 2 && $EUID != 0 ]]
here=$(dirname "$(realpath -e "$0")")
root=$(realpath -e "$here/..")
src=$(realpath -e "$1")
mkdir -- "$2"
out=$(realpath -e "$2")
image=$(sed -n 's/^image=//p' "$here/container.sh")
snapshot=$(sed -n 's/^snapshot=//p' "$here/container.sh")
busybox=$(realpath -e "$(command -v busybox)")
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$root,dst=/mainline,readonly" \
    --mount "type=bind,src=$src,dst=/original,readonly" \
    --mount "type=bind,src=$busybox,dst=/usr/local/bin/busybox,readonly" \
    --mount "type=bind,src=$out,dst=/result" \
    -e "SNAPSHOT=$snapshot" -e "OWNER=$(id -u):$(id -g)" \
    "$image" bash -euo pipefail -c '
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        pacman -Syu --noconfirm --needed base-devel git acpica python kmod openssl cpio zstd \
            btrfs-progs qemu-system-x86 qemu-system-x86-firmware edk2-ovmf
        useradd -m builder
        cd /home/builder
        runuser -u builder -- env HOME=/home/builder PATH=/usr/local/bin:/usr/bin \
            OVMF_DIR=/usr/share/edk2/x64 bash /mainline/audio/vm/signed.sh \
            /original/artifacts results /original/Module.symvers
        cp -r -- results /result/
        chown -R --no-dereference "$OWNER" /result
    '
