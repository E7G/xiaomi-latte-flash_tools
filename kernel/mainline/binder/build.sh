#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ $EUID != 0 ]] || { echo 'Build as a regular user.' >&2; exit 2; }
export WORK=${WORK:-"$HOME/.cache/mipad2/7.4.0-mipad2-ml2"}
mkdir -p "$WORK"
WORK=$(realpath -e "$WORK")
[[ "$WORK" != / && "$WORK" != *[[:space:]]* ]] || exit 2
# Keep any explicitly shared ML1 cache separate too.
export WORK="$WORK/binder"
[[ ! -L $WORK ]]
mkdir -p "$WORK"
temp=$(mktemp -d "$WORK/recipe.XXXXXXXX")
python3 -I -B "$here/recipe.py" "$temp/ml2"
bash "$temp/ml2/build.sh" "$@"
