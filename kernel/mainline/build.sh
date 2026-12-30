#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build an isolated tablet kernel. Never install to the host.
set -euo pipefail
export LC_ALL=C
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
mode=${1:-build}
case "$mode" in
    build|prepare|check) ;;
    *) echo "Usage: bash build.sh [build|prepare|check]" >&2; exit 2 ;;
esac
die() { echo "latte: $*" >&2; exit 1; }
[[ $# -le 1 && $(uname -m) == x86_64 ]] || die "Run on x86_64 Linux"
release=7.4.0-mipad2-ml1
sha=59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6
file=linux-7.4.tar.xz
jobs=${JOBS:-4}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "bad JOBS"
work=${WORK:-"$HOME/.cache/mipad2/$release"}
mkdir -p "$work"
work=$(realpath -e "$work")
[[ "$work" != / && "$work" != *[[:space:]]* ]] || die "Use a dedicated path without whitespace"
exec 9>"$work/.lock"
flock -n 9 || die "another build uses $work"
unset KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE ARCH MIPAD2_KERNEL_SOURCE MIPAD2_CROP_NEGATIVE
export ARCH=x86
# Do not run git apply in a parent repository's context.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CEILING_DIRECTORIES="$work"
if [[ -n ${TARBALL:-} ]]; then TARBALL=$(realpath -e "$TARBALL"); fi
cd "$here"
sha256sum -c --quiet SHA256SUMS
recipe=$(sha256sum patched.sha256 | cut -c1-16)
tarball=${TARBALL:-"$work/$file"}
if [[ ! -f "$tarball" ]]; then
    [[ -z ${TARBALL:-} ]] || die "TARBALL not found"
    curl -fLSs --retry 3 "https://cdn.kernel.org/pub/linux/kernel/v7.x/$file" -o "$work/download.part"
    echo "$sha  $work/download.part" | sha256sum -c -
    mv -T "$work/download.part" "$tarball"
fi
echo "$sha  $tarball" | sha256sum -c -
source_dir=$work/src-$recipe
out=$work/out-$recipe
if [[ ! -e "$source_dir" ]]; then
    fresh=$(mktemp -d "$work/unpack.XXXXXXXX")
    tar -xJf "$tarball" --no-same-owner --strip-components=1 -C "$fresh"
    (cd "$fresh"; git apply --check "$here"/patches/*.patch
        git apply --whitespace=nowarn "$here"/patches/*.patch)
    (cd "$fresh"; sha256sum --quiet -c "$here/patched.sha256")
    mv -T "$fresh" "$source_dir"
fi
[[ ! -L "$source_dir" && ! -L "$out" ]] || die 'unexpected symlink'
(cd "$source_dir"; sha256sum --quiet -c "$here/patched.sha256")
mkdir -p "$out"
cp "$here/mipad2_defconfig" "$out/.config"
kmake() { make -C "$source_dir" O="$out" LLVM=1 LOCALVERSION= "$@"; }
kmake -s olddefconfig
sh "$here/tools/config.sh" "$out/.config" mainline-7.4 > "$work/config-audit.log"
[[ $(kmake -s kernelrelease) == "$release" ]] || die "unexpected kernel release"
printf 'Source: %s\nOutput: %s\n' "$source_dir" "$out"
if [[ "$mode" == prepare ]]; then exit 0; fi
# Tests extract actual functions from the patched tree, not a hand-coded copy.
fixture=$(mktemp -d "$work/host.XXXXXXXX")
mkdir -p "$fixture/fix_file"
cp -r "$here/tests" "$fixture/fix_file/"
for d in drivers sound include; do ln -s "$source_dir/$d" "$fixture/$d"; done
while read -r test; do
    echo "Test: $test"
    (cd "$fixture"; MIPAD2_TEST_OUTPUT="$fixture" CC=clang python3 -B "fix_file/tests/mipad2-$test-test.py")
done < "$here/tests/list" | tee "$work/host.log"
if [[ "$mode" == check ]]; then
    mapfile -t targets < "$here/objects.list"
    kmake -j"$jobs" "${targets[@]}"
    exit 0
fi
kmake -j"$jobs" bzImage modules
bash "$here/tools/package.sh" "$source_dir" "$out" "$work"
