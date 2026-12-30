#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the isolated change against the matching Arch driver, not 7.4 headers.
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 ]]
here=$(dirname "$(realpath -e "$0")")
repo=https://raw.githubusercontent.com/archlinux/linux/af1d1bf3b31cc08ee10ad1c7da2222ea2ec98017
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
dir=drivers/power/supply
mkdir -p "$tmp/$dir"
for name in bq27xxx_battery.c bq27xxx_battery_i2c.c; do
    curl -fsSL --retry 3 --max-time 90 --max-filesize 131072 -o "$tmp/$dir/$name" "$repo/$dir/$name"
done
# test.sh checks original and patched SHA-256 for both files.
bash "$here/test.sh" "$tmp" "$1" "$2"
