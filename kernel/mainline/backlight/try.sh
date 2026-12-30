#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
[ "$#" = 1 ] && [ "$(id -u)" = 0 ] || { echo "usage: sudo sh $0 path/to/latte-bl.ko" >&2; exit 1; }
here=$(dirname "$(readlink -f "$0")")
rc=0
sh "$here/check.sh" || rc=$?
case "$rc" in 0) exit 0 ;; 2) ;; *) exit 1 ;; esac
[ "${1##*/}" = latte-bl.ko ] && [ -f "$1" ] && [ ! -e /sys/module/latte_bl ] || exit 1
case "$(modinfo -F vermagic "$1")" in
    "$(uname -r) "*) ;;
    *) echo 'Module release mismatch' >&2; exit 1 ;;
esac
insmod "$1"
trap 'rmmod latte_bl || echo "Unload failed; check kernel log" >&2' EXIT
trap 'exit 1' INT TERM HUP
sh "$here/check.sh"
[ -L /sys/class/backlight/latte-bl02 ] && [ -d /sys/module/latte_bl ] || exit 1
trap - EXIT INT TERM HUP
echo 'Trial active. Undo: sudo rmmod latte_bl'
