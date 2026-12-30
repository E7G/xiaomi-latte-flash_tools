#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Use trusted TG2 artifacts only. A reused package still needs fresh guest tests.
set -euo pipefail
[[ $# == 3 && $EUID != 0 ]]
case "$1" in reused|fresh) ;; *) exit 2 ;; esac
here=$(dirname "$(realpath -e "$0")")
root=$(realpath -e "$here/..")
rule=$(realpath -e "$root/../../device_files/61-mipad2-navkeys-72.rules")
src=$(realpath -e "$2")
# The container's builder UID need not be the same as the caller's.
# Stage only the verified public package, not the caller's build tree.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/input"
cp -r "$src/artifacts" "$src/Module.symvers" "$tmp/input/"
chmod -R a+rX "$tmp/input"
mkdir -- "$3"
out=$(realpath -e "$3")
image=$(sed -n 's/^image=//p' "$root/audio/container.sh")
snapshot=$(sed -n 's/^snapshot=//p' "$root/audio/container.sh")
busybox=$(realpath -e "$(command -v busybox)")
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$root,dst=/repo/kernel/mainline,readonly" \
    --mount "type=bind,src=$rule,dst=/repo/device_files/61-mipad2-navkeys-72.rules,readonly" \
    --mount "type=bind,src=$tmp/input,dst=/original,readonly" \
    --mount "type=bind,src=$busybox,dst=/usr/local/bin/busybox,readonly" \
    --mount "type=bind,src=$out,dst=/result" \
    -e "SNAPSHOT=$snapshot" -e "OWNER=$(id -u):$(id -g)" -e "MODE=$1" \
    "$image" bash -euo pipefail -c '
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        pacman -Syu --noconfirm --needed base-devel git acpica python kmod openssl cpio zstd \
            systemd btrfs-progs qemu-system-x86 qemu-system-x86-firmware edk2-ovmf
        useradd -m builder
        cd /home/builder
        chown builder /result
        runuser -u builder -- env HOME=/home/builder PATH=/usr/local/bin:/usr/bin \
            OVMF_DIR=/usr/share/edk2/x64 MODE="$MODE" bash /repo/kernel/mainline/touchguard/retest.sh
        chown -R --no-dereference "$OWNER" /result
    '
