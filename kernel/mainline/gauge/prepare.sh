#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Stage and test a one-file change outside any source tree or installation.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 ]] || {
    echo 'Usage: bash prepare.sh LINUX_SOURCE NEW_DIRECTORY (regular user)' >&2; exit 2;
}
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
here=$(dirname "$(realpath -e "$0")")
file=drivers/power/supply/bq27xxx_battery.c
source=$(realpath -e "$1/$file")
sha=$(sha256sum < "$source" | cut -d' ' -f1)
case "$sha" in
    7ac7584accdd9ded4780b4fc5dd136abac367d50f6b3df964f0e2273557b4ccc)
        label=7.4
        after=524aa3f7878aa191036cddb2eb66eedae5c2623501f9a55a16307d20dba3a994 ;;
    47fb68458ddbfa68fedc906b2317556b8686896c433393fbfcec0c5936a58908)
        label=7.3.11-arch1
        after=d8428b9f3f7e5c44a6ff54c25670d41e18559d3bc646d565d5382aee1eb455ac ;;
    *) echo 'Not a known original fuel gauge source; no output created.' >&2; exit 1 ;;
esac
fixture=$here/../tests/mipad2-bq27520-status-test.py
echo "7efe268811fff0021c67b51554f34924eda82bb1c678b775013cf20a1b01e95d  $fixture" | sha256sum -c -
echo "952e8ab3c31ebd128dd9c01326e7ccdde531d536c3dbb405e8cc064fc327f53c  $here/discharge.patch" | sha256sum -c -
mkdir -- "$2"
cd "$2"
mkdir -p drivers/power/supply
install -m644 "$source" "$file"
echo "$sha  $file" | sha256sum -c -
# git apply would otherwise silently skip paths under a parent checkout.
export GIT_CEILING_DIRECTORIES="$(dirname "$(pwd -P)")"
git apply "$here/discharge.patch"
echo "$after  $file" | sha256sum -c -
python3 -IB "$fixture" --source "$file"
echo "$after  $file" > SHA256SUMS
echo "Linux $label: staged only $file; input tree unmodified."
