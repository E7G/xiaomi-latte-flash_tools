#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Rebuild both tool sets from the checked-out files. Never stage on this host.
set -euo pipefail
export LC_ALL=C
[[ $EUID != 0 && ( $# == 1 || $# == 3 ) ]] || {
    echo 'Usage as a regular user: bash test-tablet-kit.sh MAP1_ZIP [LPAT31_TAR_ZST SERIAL_HELPER]' >&2
    exit 2
}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
zip=$(realpath -e "$1")
if (( $# == 3 )); then
    lp=$(realpath -e "$2")
    serial=$(realpath -e "$3")
fi
tmp=$(mktemp -d -t map1-tools.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
bash "$here/prepare.sh" verified "$zip"
(cd verified; sha256sum --strict --quiet -c SHA256SUMS)
test "$(find verified/kit -type f | wc -l)" = 20
test -z "$(find verified/kit -type l -print -quit)"
if bash "$here/prepare.sh" verified "$zip" 2>duplicate; then exit 3; fi
grep -Fq 'new directory' duplicate
truncate -s 51035699 wrong.zip
if bash "$here/prepare.sh" bad wrong.zip >invalid 2>&1; then exit 4; fi
grep -Fq 'FAILED' invalid
test ! -e bad
test -z "$(find . -name '.map1-prepare.*' -print -quit)"
python3 -I -B "$here/tablet-kit.py" lab --with-tests
(cd lab; sha256sum --strict --quiet -c KIT.sha256; sha256sum --strict --quiet -c ../verified/kit/KIT.sha256)
echo 'MAP1_KIT_VERIFIED=1 (no host boot changes)'
if (( $# == 3 )); then
    bash lab/arch/test-handoff.sh "$serial"
    bash lab/tablet/test-stage.sh "$zip" "$lp"
fi
