#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Validate the reduced map together with the other board patches. No boot image.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
dir=$(dirname "$(realpath -e "$0")")/..
base=$(realpath "$dir/..")
archive=$(realpath -e "$1")
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $archive" | sha256sum -c -
(cd "$base"; sha256sum --quiet -c SHA256SUMS)
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
tar --no-same-owner -xJf "$archive"
cd linux-7.4
export GIT_CEILING_DIRECTORIES="$work"
# Keep the DSI brightness repair, LP8556 support and thermal limit API.
# Apply the other six files in 02-display.patch only in the original ML1/ML2 recipes.
for patch in "$base"/patches/*.patch; do
    if [[ $patch == */02-display.patch ]]; then
        git apply --include='drivers/gpu/drm/i915/display/vlv_dsi.c' \
            --include='drivers/video/backlight/*' --include='include/linux/backlight.h' "$patch"
    else
        git apply --whitespace=nowarn "$patch"
    fi
done
git apply "$dir/chv-init.patch"
awk 'NR==FNR { stock[$2]=1; next } !($2 in stock)' "$dir/stock.sha256" "$base/patched.sha256" > "$out/board.sha256"
[[ $(wc -l < "$out/board.sha256") == 71 ]]
cat "$dir/stock.sha256" >> "$out/board.sha256"
echo '01c1311d635966dab3791fddbcee882a447b5309d6968980d7648796194981f3  drivers/gpu/drm/i915/display/intel_display_power_map.c' >> "$out/board.sha256"
sha256sum --quiet -c "$out/board.sha256"
cp "$base/mipad2_defconfig" .config
scripts/config --set-str LOCALVERSION -mipad2-display-test
kmake() { make -s ARCH=x86_64 LOCALVERSION= "$@"; }
kmake olddefconfig
[[ $(kmake kernelrelease) == 7.4.0-mipad2-display-test ]]
grep -qx 'CONFIG_DRM_I915=y' .config
grep -qx 'CONFIG_BACKLIGHT_LP855X=y' .config
targets=(drivers/gpu/drm/i915/display/{intel_display_driver,intel_display_power,intel_display_power_well,intel_display_power_map,intel_quirks,vlv_dsi}.o
         drivers/video/backlight/{backlight,lp855x_bl}.o drivers/thermal/intel/int340x_thermal/int3406_thermal.o)
kmake -j"${JOBS:-4}" "${targets[@]}"
sha256sum "${targets[@]}" > "$out/board-objects.sha256"
cp .config "$out/board.config"
echo 'Board: 71 retained, six upstream, one new map; nine objects compiled.'
