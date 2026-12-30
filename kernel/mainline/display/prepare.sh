#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Import the exact released build for offline review. Never touch /boot or install.
set -euo pipefail
export LC_ALL=C
umask 077
if [[ $EUID == 0 || ( $# != 1 && $# != 2 ) ]]; then
    echo "Usage (ordinary Linux user): bash prepare.sh NEW_DIRECTORY [ORIGINAL_ZIP]" >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ -n $1 && ! -e $1 && ! -L $1 ]] || { echo 'Need a new directory' >&2; exit 2; }
out=$(realpath -m -- "$1")
parent=$(dirname -- "$out")
[[ -d $parent && -w $parent && ! -e $out && ! -L $out ]]
case "$out/" in /boot/*|/etc/*|/usr/*|/var/lib/mipad2-kernel/*) exit 2 ;; esac
work=$(mktemp -d -- "$parent/.map1-prepare.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
zip=mipad2-7.4-map1-display-lab.zip
if (( $# == 2 )); then
    [[ -f $2 && ! -L $2 && $(stat -c %s -- "$2") == 51035699 ]] || { echo 'Wrong ZIP type or size' >&2; exit 2; }
    head -c 51035700 -- "$2" > "$work/$zip"
else
    curl -fLsS --retry 2 --max-filesize 51035699 --max-time 600 -o "$work/$zip" \
        "https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-map1-display-lab-20261230/$zip"
fi
(
    cd "$work"
    echo "910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9  $zip" | sha256sum -c -
    python3 -I -B "$here/tablet-kit.py" kit
    echo '641030d2a6d5c77fc39366b92204712d5e0058cd1af35d5eda1c8df8783d9431  kit/KIT.sha256' | sha256sum -c -
    (cd kit; sha256sum --strict --quiet -c KIT.sha256)
    python3 -I -B kit/arch/verify.py "$zip" | tee verified.txt
    sha256sum "$zip" kit/KIT.sha256 verified.txt > SHA256SUMS
)
mv -T --no-clobber -- "$work" "$out"
[[ ! -e $work ]] || { echo 'Destination already exists' >&2; exit 1; }
trap - EXIT
printf 'MAP1_READY_FOR_REVIEW=%s\n' "$out"
