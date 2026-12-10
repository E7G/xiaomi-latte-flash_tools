#!/usr/bin/env bash
# Build an isolated SDK from Arch package bytes and trusted package signatures.
set -Eeuo pipefail
umask 077
[[ $# = 2 ]]
pacs=$(realpath -e -- "$1")
extra=$(realpath -e -- "$2")
sdk=$(mktemp -d /dev/shm/mipad2-r94-vm-sdk.XXXXXXXX)
trap 'rc=$?; if (( rc )); then [[ "$sdk" == /dev/shm/mipad2-r94-vm-sdk.???????? ]] && find -P "$sdk" -xdev -depth -delete; fi' EXIT
unpack() {
    local where=$1 pkg=$2
    test -f "$where/$pkg"
    test -f "$where/$pkg.sig"
    pacman-key --verify "$where/$pkg.sig" "$where/$pkg" >&2
    bsdtar -xf "$where/$pkg" -C "$sdk" --exclude=.BUILDINFO --exclude=.MTREE --exclude=.PKGINFO --exclude=.INSTALL
}
for pkg in qemu-common-11.1.3-1-x86_64.pkg.tar.zst qemu-system-x86-11.1.3-1-x86_64.pkg.tar.zst \
           qemu-system-x86-firmware-11.1.3-1-x86_64.pkg.tar.zst edk2-ovmf-202608-1-any.pkg.tar.zst \
           grub-2:2.16-1-x86_64.pkg.tar.zst cpio-2.15-3-x86_64.pkg.tar.zst \
           capstone-5.0.9-1-x86_64.pkg.tar.zst libpng-1.6.59-1-x86_64.pkg.tar.zst \
           pixman-0.46.4-1-x86_64.pkg.tar.zst libjpeg-turbo-3.2.1-1-x86_64.pkg.tar.zst \
           snappy-1.3.1-1-x86_64.pkg.tar.zst rdma-core-66.0-1-x86_64.pkg.tar.zst \
           libslirp-4.9.7-1-x86_64.pkg.tar.zst vde2-2.3.3-10-x86_64.pkg.tar.zst \
           libxdp-1.6.3-2-x86_64.pkg.tar.zst libcbor-0.14.0-1-x86_64.pkg.tar.zst \
           ndctl-85-1-x86_64.pkg.tar.zst dtc-1:1.8.1-1-x86_64.pkg.tar.zst \
           libnl-3.12.0-1-x86_64.pkg.tar.zst; do
    unpack "$pacs" "$pkg"
done
for pkg in mtools-4.0.50-1-x86_64.pkg.tar.zst mkinitcpio-busybox-1.36.1-1-x86_64.pkg.tar.zst; do
    unpack "$extra" "$pkg"
done
export LD_LIBRARY_PATH="$sdk/usr/lib"
for bin in qemu-system-x86_64 grub-mkstandalone; do
    test -x "$sdk/usr/bin/$bin"
    libs=$(ldd "$sdk/usr/bin/$bin")
    [[ "$libs" != *'not found'* ]]
done
"$sdk/usr/bin/qemu-system-x86_64" --version >&2
printf '%s\n' "$sdk"
