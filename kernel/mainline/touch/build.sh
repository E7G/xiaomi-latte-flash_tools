#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build only. Never install or load a module.
set -euo pipefail
[[ $# == 1 || $# == 2 ]] || { echo "usage: bash $0 NEW_OUTPUT_DIR [KERNEL_BUILD_DIR]" >&2; exit 2; }
here=$(dirname "$(realpath -e "$0")")
kdir=$(realpath -e "${2:-/lib/modules/$(uname -r)/build}")
release=$(cat "$kdir/include/config/kernel.release")
[[ $release == 7.3.11-arch1-2 || $release =~ ^7\.4(\.[0-9]+)?([-+].*)?$ && ${release,,} != *mipad2* ]] ||
    { echo "Expected stock 7.4 or Arch 7.3.11-arch1-2, got: $release" >&2; exit 1; }
[[ $# == 2 || $release == "$(uname -r)" ]] || { echo "Running kernel mismatch" >&2; exit 1; }
[[ -s $kdir/Module.symvers ]] || { echo "Missing Module.symvers; install matching headers" >&2; exit 1; }
mkdir -- "$1"
out=$(realpath -e "$1")
cp "$here"/module/{Makefile,latte-touch.c} "$out/"
make -s -C "$kdir" M="$out" W=1 modules
[[ $(modinfo -F vermagic "$out/latte-touch.ko") == "$release "* ]]
echo "Built for $release (not installed): $out/latte-touch.ko"
