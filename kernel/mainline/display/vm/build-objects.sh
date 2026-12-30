#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build both consumers of intel_display_power_map.c in an isolated tree.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
archive=$(realpath -e "$1")
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $archive" | sha256sum -c -
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
tar --no-same-owner -xJf "$archive"
cd linux-7.4
export GIT_CEILING_DIRECTORIES="$work"
git apply --check "$here/../chv-init.patch"
git apply "$here/../chv-init.patch"
map=drivers/gpu/drm/i915/display/intel_display_power_map
xe=drivers/gpu/drm/xe/i915-display/intel_display_power_map
echo "01c1311d635966dab3791fddbcee882a447b5309d6968980d7648796194981f3  $map.c" | sha256sum -c -
kmake() { make -s ARCH=x86_64 LOCALVERSION= "$@"; }
kmake tinyconfig
scripts/config -e 64BIT -e MODULES -e PCI -e DMI -e ACPI -e DRM -e DRM_I915 -m DRM_XE -e DRM_XE_DISPLAY
kmake olddefconfig
for key in 64BIT MODULES PCI DMI ACPI DRM DRM_I915 DRM_XE_DISPLAY; do
    grep -qx "CONFIG_$key=y" .config || { echo "missing $key" >&2; exit 1; }
done
grep -qx CONFIG_DRM_XE=m .config
[[ $(kmake kernelrelease) == 7.4.0 ]]
kmake -j"${JOBS:-4}" "$map.o" "$xe.o"
for file in "$map.o" "$xe.o"; do
    nm "$file" > "$out/$(basename "$(dirname "$file")").symbols"
    grep -q ' T intel_display_power_map_init$' "$out/$(basename "$(dirname "$file")").symbols"
done
cp .config "$out/gpu.config"
sha256sum "$map.c" "$map.o" "$xe.o" > "$out/gpu.sha256"
