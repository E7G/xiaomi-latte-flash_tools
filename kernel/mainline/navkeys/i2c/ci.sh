#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
[[ $EUID != 0 && $# == 2 ]]
here=$(dirname "$(realpath -e "$0")")
inputs=$(realpath -e "$1")
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $inputs/linux-7.4.tar.xz" | sha256sum -c -
mkdir packages
for name in linux linux-headers; do
    ln -s "$inputs/$name.pkg.tar.zst" "packages/$name-7.3.11.arch1-2-x86_64.pkg.tar.zst"
done
# stage_arch verifies both package digests before extraction.
bash "$here/test.sh" --arch "$work/packages" "$out/arch"
tar --no-same-owner -xJf "$inputs/linux-7.4.tar.xz"
JOBS=4 bash "$here/build.sh" "$work/linux-7.4" "$work/build"
bash "$here/test.sh" "$work/build" "$out/upstream"
cmp "$out/arch/result.txt" "$out/upstream/result.txt"
