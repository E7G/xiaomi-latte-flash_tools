#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the changed board and ASoC path, not an installer or a boot image.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
base=$(realpath -e "$(dirname "$(realpath -e "$0")")/../..")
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
table=sound/soc/intel/common/soc-acpi-intel-cht-match.c
for patch in "$base"/patches/*.patch; do
    git apply --whitespace=nowarn --exclude="$table" "$patch"
done
git apply "$base/audio/scoped.patch"
awk -v table="$table" '$2 != table' "$base/patched.sha256" > "$out/board.sha256"
[[ $(wc -l < "$out/board.sha256") == 76 ]]
echo "90cff0d2d2a3c02d34cfc1390b22e9cb5eb4f64f5790ff23ed7f9a20e2e07692  $table" >> "$out/board.sha256"
sha256sum --quiet -c "$out/board.sha256"
mkdir -p fix_file/tests
for test in links swnode; do
    file=mipad2-rt5659-$test-host-test.py
    cp "$base/tests/$file" fix_file/tests/
    python3 -IB "fix_file/tests/$file" | tee "$out/$test.txt"
done
cp "$base/mipad2_defconfig" .config
scripts/config --set-str LOCALVERSION -mipad2-audio-test
kmake() { make -s ARCH=x86_64 LOCALVERSION= "$@"; }
kmake olddefconfig
[[ $(kmake kernelrelease) == 7.4.0-mipad2-audio-test ]]
for setting in X86_ANDROID_TABLETS=y SND_SST_ATOM_HIFI2_PLATFORM_ACPI=m \
    SND_SOC_INTEL_CHT_BSW_RT5659_MACH=m SND_SOC_RT5659=m SND_SOC_TFA989X=y; do
    grep -qx "CONFIG_$setting" .config
done
targets=(drivers/platform/x86/x86-android-tablets/{core,other}.o
         sound/soc/{soc-acpi,codecs/rt5659,codecs/tfa989x}.o
         sound/soc/intel/{atom/sst/sst_acpi,boards/cht_bsw_rt5659}.o "${table%.c}.o")
kmake -j"${JOBS:-4}" "${targets[@]}"
sha256sum "${targets[@]}" > "$out/objects.sha256"
cp .config "$out/board.config"
echo "Board: 76 files retained, one scoped selector; eight objects compiled."
