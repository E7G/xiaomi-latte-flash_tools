#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Standalone lab only; never install or set a boot target.
set -euo pipefail
umask 077
[[ $# == 1 && $EUID != 0 && $(uname -m) == x86_64 ]] || {
    echo "usage: bash $0 NEW_OUTPUT (ordinary Linux user, Docker)" >&2; exit 2;
}
here=$(dirname "$(realpath -e "$0")")
tmp=$(mktemp -d -t latte-map1.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
python3 -I -B "$here/harness.py" "$tmp/mainline"
bash "$tmp/mainline/display/container.sh" "$1"
