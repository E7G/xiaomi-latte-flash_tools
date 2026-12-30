#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by test-vm.sh. Only accept the exact pair verified against Arch signatures.
version=7.3.11-arch1-2
pkgver=7.3.11.arch1-2-x86_64.pkg.tar.zst
(
    cd "$packages"
    sha256sum --strict -c - <<SUMS
2cdd6fd236e8a7a7083e226ef45231132e24120c369b6c418c13a4ec989f92f1  linux-headers-$pkgver
a26197d0d41e819ac89554e80f9383137c5e7e8441145ac5bd81e28d14beec82  linux-$pkgver
SUMS
)
base=usr/lib/modules/$version
mkdir packages
bsdtar -C packages -xf "$packages/linux-headers-$pkgver" "$base/build"
bsdtar -C packages -xf "$packages/linux-$pkgver" "$base/vmlinuz" "$base/modules.builtin" \
    "$base/modules.builtin.modinfo" "$base/modules.order" "$base/kernel/drivers/hid"
base=$work/packages/$base
k=$base/build
image=$base/vmlinuz

stage_arch() {
    local dst=root/lib/modules/$version f
    mkdir -p "$dst" root/lib64
    cp "$base"/modules.builtin* "$base/modules.order" "$dst/"
    if [[ ${1:-hid} == hid ]]; then
        for f in hid-multitouch i2c-hid/i2c-hid i2c-hid/i2c-hid-of; do
            cp "$base/kernel/drivers/hid/$f.ko.zst" "$dst/"
        done
        depmod -b "$work/root" "$version"
    fi

    # BusyBox ash can prefer built-in applets even when kmod is on PATH.
    # Use the same shell and compressed-module reader as an Arch installation.
    cp "$(command -v kmod)" root/bin/kmod
    for f in modprobe modinfo insmod rmmod; do ln -sf kmod "root/bin/$f"; done
    cp /usr/bin/bash root/bin/bash
    ln -sf bash root/bin/sh
    ldd /usr/bin/bash "$(command -v kmod)" > deps
    if grep -F 'not found' deps; then exit 1; fi
    while read -r f; do cp -L "$f" root/lib/; done < <(awk '$2=="=>" { print $3 }' deps)
    cp -L /lib64/ld-linux-x86-64.so.2 root/lib64/
}
