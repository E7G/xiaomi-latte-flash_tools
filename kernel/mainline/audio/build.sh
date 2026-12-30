#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Isolated AUD1 lab. Never install or alter a boot entry.
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 && $(uname -m) == x86_64 ]] || {
    echo "Usage: bash audio/build.sh NEW_OUTPUT (ordinary Linux user)" >&2; exit 2;
}
here=$(dirname "$(realpath -e "$0")")
mkdir -- "$1"
root=$(realpath -e "$1")
[[ $root != *[[:space:]]* ]]
python3 -IB "$here/recipe.py" "$root/recipe"
export WORK="$root/work"
bash "$root/recipe/build.sh" build
bash "$here/vm/signed.sh" "$WORK"/package.*/artifacts "$root/results" "$WORK"/out-*/Module.symvers
