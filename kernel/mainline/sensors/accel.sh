#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Optional local fallback. No triggers, restarts, module loading or boot changes.
set -eu
PATH=/usr/bin:/bin
export PATH
name=78-mipad2-accel.rules
dir=/etc/udev/rules.d
target=$dir/$name
hash=41f45988d36a5b695be8c93d94d5a877c7e0a882b66d592b7f1627c4aca2609e
fail() { echo "$*" >&2; exit 1; }
same() {
    [ -f "$1" ] && [ ! -L "$1" ] &&
        [ "$(sha256sum <"$1")" = "$hash  -" ]
}
[ "$#" = 1 ] || fail 'Usage: sh accel.sh check|install|remove'
case "$1" in
    check|install) ;;
    remove)
        [ "$(id -u)" = 0 ] || fail 'Use sudo to remove'
        same "$target" || fail 'Not our exact rule; nothing removed'
        rm "$target"
        echo 'Removed; takes effect at next boot.'
        exit 0 ;;
    *) fail 'Usage: sh accel.sh check|install|remove' ;;
esac

[ "$(cat /sys/class/dmi/id/sys_vendor)" = 'Xiaomi Inc' ] &&
    [ "$(cat /sys/class/dmi/id/product_name)" = Mipad2 ] || fail 'Not a Mi Pad 2'
if [ -e "$target" ] || [ -L "$target" ]; then
    same "$target" || fail 'Local rule differs; will not overwrite'
    echo 'Exact rule already present; no changes.'
    exit 0
fi
for base in /usr/lib /usr/local/lib /run; do
    path=$base/udev/rules.d/$name
    if [ -e "$path" ] || [ -L "$path" ]; then fail "Refusing to shadow $path"; fi
done

device=
for file in /sys/bus/iio/devices/iio:device*/name; do
    [ -r "$file" ] && [ "$(cat "$file")" = accel_3d ] || continue
    d=${file%/name}
    [ "$(cat "$d/../modalias")" = platform:HID-SENSOR-200073 ] || continue
    case "$(readlink -f "$d")" in
        */001F:8086:000[12].*/HID-SENSOR-200073.*/iio:device*) ;;
        *) continue ;;
    esac
    for attr in in_accel_x_raw in_accel_y_raw in_accel_z_raw; do
        [ -f "$d/$attr" ] || fail "Missing $attr"
    done
    for attr in mount_matrix in_mount_matrix in_accel_mount_matrix; do
        if [ -e "$d/$attr" ]; then
            echo "Kernel already supplies $d/$attr; no changes."
            exit 0
        fi
    done
    [ -z "$device" ] || fail 'Ambiguous accelerometer'
    device=$d
done
[ -n "$device" ] || fail 'No supported Intel ISH accelerometer'
props=$(udevadm info --query=property --path="$device") || fail 'Cannot inspect udev properties'
if printf '%s\n' "$props" | grep -q '^ACCEL_MOUNT_MATRIX='; then
    echo 'Existing udev calibration; no changes.'
    exit 0
fi
echo "Eligible: $device"
[ "$1" = install ] || exit 0
[ "$(id -u)" = 0 ] || fail 'Use sudo to install'
[ -d "$dir" ] && [ ! -L "$dir" ] || fail 'Expected local rules directory'
umask 077
tmp=$(mktemp "$dir/.latte-accel.XXXXXXXX")
trap 'rm -f "$tmp"' EXIT
cat "$(dirname "$0")/$name" > "$tmp"
same "$tmp" || fail 'Rule hash mismatch'
chmod 0644 "$tmp"
ln -T "$tmp" "$target"
echo 'Installed; takes effect at next boot. No services restarted.'
