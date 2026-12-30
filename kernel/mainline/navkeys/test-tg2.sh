#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Use only trusted, freshly built TG2 artifacts. Not a publisher identity check.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]]
here=$(dirname "$(realpath -e "$0")")
art=$(realpath -e "$1")
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
python3 -IB "$here/../touchguard/recipe.py" recipe
cmp recipe/SHA256SUMS "$art/recipe.sha256"
cmp recipe/patched.sha256 "$art/patched.sha256"
(cd "$art"; sha256sum --quiet -c SHA256SUMS)
python3 -IB recipe/arch/verify-pair.py "$art"
cp --reflink=auto "$art/vmlinuz-7.4.0-mipad2-tg2" tg2
. "$here/evdev-vm.sh"
sha256sum tg2 >> "$out/tested.sha256"
boot tg2 Mipad2 74
boot tg2 Mipad20 none
echo "87e5c87436ec48b14accc26a4b41d6a4f8e4e256ba485fa450c0be7d5779e34a  $out/result.txt" | sha256sum -c -
