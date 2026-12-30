#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Rebuild only the external modules. Never boot or install the packages on the host.
set -euo pipefail
[[ $# == 1 && $EUID != 0 && $(uname -m) == x86_64 ]]
src=$(dirname "$(realpath -e "$0")")/..
busybox=$(realpath -e "$(command -v busybox)")
elf=$(readelf -l "$busybox")
[[ $elf != *INTERP* ]] || { echo "Static BusyBox required" >&2; exit 2; }
image=docker.io/library/archlinux:base-devel-20261122.0.629543@sha256:949ecb1661609ab7e8f6854ba03efd62792e7a796313738e94b040c095c20d91
snapshot=2026/12/26
mkdir -- "$1"
out=$(realpath -e "$1")
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$(realpath "$src"),dst=/touch,readonly" \
    --mount "type=bind,src=$busybox,dst=/usr/local/bin/busybox,readonly" \
    --mount "type=bind,src=$out,dst=/result" \
    -e "SNAPSHOT=$snapshot" -e "SDK=$image" -e "OWNER=$(id -u):$(id -g)" \
    "$image" bash -euo pipefail -c '
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        pacman -Syu --noconfirm --needed base-devel acpica bc cpio curl libelf libarchive kmod \
            openssl pahole xxhash zstd qemu-system-x86 qemu-system-x86-firmware edk2-ovmf
        useradd -m builder
        cd /home/builder
        for name in linux linux-headers; do
            file=$name-7.3.11.arch1-2-x86_64.pkg.tar.zst
            curl -fsSL --retry 3 --max-time 420 -o "$file" "https://archive.archlinux.org/packages/l/$name/$file"
        done
        # test-vm.sh verifies both SHA-256 digests before extracting the packages.
        rc=0
        runuser -u builder -- env PATH=/usr/local/bin:/usr/bin bash /touch/vm/test-vm.sh --arch . vm || rc=$?
        if [[ -d vm ]]; then cp -r vm/. /result/; fi
        pacman -Q | LC_ALL=C sort > /result/sdk-packages.txt
        printf "image=%s\narchive=%s\n" "$SDK" "$SNAPSHOT" > /result/sdk-pins.txt
        sha256sum /usr/local/bin/busybox > /result/busybox.sha256
        chown -R --no-dereference "$OWNER" /result
        exit "$rc"
    '
