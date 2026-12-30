#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boot the full four-option patch, comparing with gauge/enum's stock VM.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
archive=$(realpath -e "$1")
pair=$(realpath -e "$2")
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $archive" | sha256sum -c -
[[ ! -e $3 && ! -L $3 ]]
out=$(realpath -m "$3")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export GIT_CEILING_DIRECTORIES="$work"
tar --no-same-owner -xJf "$archive"
bash "$here/compose.sh" linux-7.4 review bluetooth anf1 discharge exact
echo '27b26970e296c5c793e70aa71b55234b2f146efa346d0b23e77dcea5d55ca11c  review/mipad2.patch' | sha256sum -c -
(
    cd linux-7.4
    sha256sum --strict -c ../review/before.sha256
    git apply ../review/mipad2.patch
    sha256sum --strict -c ../review/after.sha256
    mkdir ../build
    cp "$pair/build/.config" ../build/
    kmake() { make -s O="$work/build" ARCH=x86_64 LOCALVERSION= "$@"; }
    kmake olddefconfig
    cmp "$pair/build/.config" ../build/.config
    kmake -j"${JOBS:-4}" bzImage modules
)
bash "$here/../gauge/enum/test.sh" --exact "$work" "$pair" "$out"
cp -r review "$out/"
