#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Install the local bridge on qualified kernels, never reload or trigger devices.
set -eu
PATH=/usr/bin:/bin
export PATH
dir=/etc/udev/rules.d
name=61-mipad2-navkeys-74.rules
target=$dir/$name
hash=f51cbf5ca8a4b9481195fdb2c2de961d910caf9eb7560ddb58b804eae7a753f1
aud1=57d0a304b5a7cac0b187710a6df19f1ab13a0a8b5cba2cb930214b94222e4660
previous=69e4fc1353b69549baa0006fadf8e906b50338a0f90dd3f3d3f0b8f6fe0f6101
legacy=f65e8277bb420a0da173694eb4f528fd15c3857d3a30f9938b62723fbf7d6774
fail() { echo "$*" >&2; exit 1; }
ours() {
    [ -f "$1" ] && [ ! -L "$1" ] && [ "$(sha256sum <"$1")" = "$hash  -" ]
}
[ "$#" = 1 ] || fail 'Usage: sh navkeys.sh check|install|remove'
case "$1" in
    check|install) ;;
    remove)
        [ "$(id -u)" = 0 ] || fail 'Use sudo to remove'
        # Only remove a byte-for-byte match to a published local rule.
        for hash in "$hash" "$aud1" "$previous" "$legacy"; do
            if ours "$target"; then
                rm "$target"
                echo 'Removed; effective at next boot.'
                exit 0
            fi
        done
        fail 'Not our exact rule; nothing removed' ;;
    *) fail 'Usage: sh navkeys.sh check|install|remove' ;;
esac

case "$(uname -r)" in
    7.4.0|7.4.0-mipad2-ml[12]|7.4.0-mipad2-aud1|7.4.0-mipad2-tg2|7.4.0-mipad2-map1|7.3.11-arch1-2) ;;
    *) fail 'Expected 7.4.0, ML1/ML2/MAP1/AUD1/TG2 or Arch 7.3.11-arch1-2' ;;
esac
dmi=/sys/class/dmi/id
[ "$(cat "$dmi/sys_vendor")" = 'Xiaomi Inc' ] &&
    [ "$(cat "$dmi/product_name")" = Mipad2 ] || fail 'Not a Mi Pad 2'
for path in /etc/systemd/system/mipad2-navkeys.service /usr/local/libexec/mipad2-navkeys.py; do
    [ ! -e "$path" ] || fail "Legacy remapper found: $path"
done
for base in /usr/lib /usr/local/lib /run; do
    path=$base/udev/rules.d/$name
    if [ -e "$path" ] || [ -L "$path" ]; then fail "Refusing to shadow $path"; fi
done
event=
for d in /sys/class/input/event*; do
    [ -r "$d/device/name" ] || continue
    [ "$(cat "$d/device/name")" = 'hid-over-i2c 2808:509C Keyboard' ] || continue
    [ "$(cat "$d/device/phys")" = i2c-FTSC1000 ] || continue
    [ -z "$event" ] || fail 'Ambiguous keyboard'
    event=$d
done
[ -n "$event" ] || fail 'No software-enumerated FTSC1000 keyboard'
keymap=$(systemd-hwdb query "evdev:name:FTSC1000:00 2808:509C Keyboard:$(cat "$dmi/modalias")")
for pair in 70016=menu 70029=leftmeta 7002a=back 700e0=reserved 700e3=reserved; do
    printf '%s\n' "$keymap" | grep -Fxq "KEYBOARD_KEY_$pair" || fail "Unexpected systemd keyboard map: $pair"
done
if [ -e "$target" ] || [ -L "$target" ]; then
    ours "$target" || fail 'Local rule differs; will not overwrite'
    echo 'Exact rule already present; no changes.'
    exit 0
fi
props=$(udevadm info --query=property "$event")
if printf '%s\n' "$props" | grep -q '^KEYBOARD_KEY_'; then
    fail 'Keyboard already has a udev map'
fi
echo "Eligible: $event"
[ "$1" = install ] || exit 0
[ "$(id -u)" = 0 ] || fail 'Use sudo to install'
[ -d "$dir" ] && [ ! -L "$dir" ] || fail 'Expected local rules directory'
umask 077
tmp=$(mktemp "$dir/.latte-keys.XXXXXXXX")
trap 'rm -f "$tmp"' EXIT
cat "$(dirname "$0")/$name" > "$tmp"
ours "$tmp" || fail 'Rule hash mismatch'
chmod 0644 "$tmp"
ln -T "$tmp" "$target"
echo 'Installed; effective at next boot. No services restarted.'
