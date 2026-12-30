#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Explicit one-boot trial. Never install or configure autoload.
set -eu
[ "$#" = 1 ] && [ "$(id -u)" = 0 ] || { echo "usage: sudo sh $0 path/to/latte-touch.ko" >&2; exit 1; }
here=$(dirname "$(readlink -f "$0")")
check() { sh "$here/check.sh"; }
rc=0
check || rc=$?
case "$rc" in
    0) exit 0 ;;
    2) ;;
    *) exit 1 ;;
esac
[ "${1##*/}" = latte-touch.ko ] && [ -f "$1" ] || exit 1
case "$(modinfo -F vermagic "$1")" in
    "$(uname -r) "*) ;;
    *) echo 'Module release mismatch' >&2; exit 1 ;;
esac
[ -d /sys/bus/hid/drivers/hid-multitouch ] || modprobe hid_multitouch
[ -d /sys/bus/i2c/drivers/i2c_hid_of ] || modprobe i2c_hid_of
[ -d /sys/bus/hid/drivers/hid-multitouch ] && [ -d /sys/bus/i2c/drivers/i2c_hid_of ] || exit 1
insmod "$1"
rollback() {
    echo 'Trial incomplete; unloading latte_touch' >&2
    rmmod latte_touch || echo 'Unload failed; check kernel log and reboot to recover' >&2
}
trap rollback EXIT
trap 'exit 1' INT TERM HUP
for n in 1 2 3 4 5 6 7 8; do
    sleep 1
    if check 2>/dev/null; then
        trap - EXIT INT TERM HUP
        echo 'Verify actual taps with evtest. Undo: sudo rmmod latte_touch'
        exit 0
    fi
done
exit 1
