#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
# Real udev events only inside the disposable QEMU guest.
set -eu
[ "$$" = 1 ] && [ -f /latte-nav-guest ] || exit 2
bb=/bin/busybox
trap 'echo "NAV_FAIL=$?"; $bb tail /tmp/daemon || :; $bb poweroff -f' EXIT
$bb mount -t devtmpfs devtmpfs /dev
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
test -d /sys/firmware/efi
read -r mode < /latte-nav-guest
case "$mode" in
    arch-*) $bb insmod /hid-multitouch.ko; $bb insmod /uhid.ko ;;
esac
echo "NAV_RELEASE=$($bb uname -r)"
/keys &
pid=$!
for i in $($bb seq 150); do
    [ ! -f /ready ] || break
    $bb sleep 0.1
done
test -f /ready
dev=
for d in /sys/class/input/event*; do
    [ "$($bb cat "$d/device/name")" = 'hid-over-i2c 2808:509C Keyboard' ] || continue
    [ "$($bb cat "$d/device/phys")" = i2c-FTSC1000 ]
    [ -z "$dev" ]
    dev=$d
done
test -n "$dev"
for cmd in cat chmod dirname grep id ln mktemp readlink rm sha256sum; do
    "$bb" ln -s busybox "/bin/$cmd"
done
rule=61-mipad2-navkeys-74.rules
target=/etc/udev/rules.d/$rule
setup() { "$bb" sh /source/navkeys.sh "$1"; }
case "$mode" in
    ml[12]-Mipad2|map1-Mipad2|aud1-Mipad2|tg2-Mipad2|arch-Mipad2)
        setup check
        test ! -e "$target"
        setup install
        setup install
        $bb cmp "$target" "/source/$rule"
        setup remove
        test ! -e "$target"
        echo custom > "$target"
        if setup install || setup remove; then exit 1; fi
        [ "$($bb cat "$target")" = custom ]
        $bb rm "$target"
        setup install ;;
    baseline-Mipad2) test ! -e "$target" ;;
    *)
        if setup install; then exit 1; fi
        test ! -e "$target"
        if [ "$mode" = only74-Mipad2 ]; then
            $bb rm /usr/lib/udev/rules.d/61-mipad2-navkeys-72.rules
        fi
        # Test coexistence even if someone copied the rule manually.
        $bb cp "/source/$rule" "$target" ;;
esac
# A negative control must prove udev processed the event, not just lack a map.
echo 'ACTION=="add", SUBSYSTEM=="input", KERNEL=="event[0-9]*", ENV{LATTE_GUEST_EVENT}="1"' > /etc/udev/rules.d/99-latte-guest.rules
SYSTEMD_LOG_LEVEL=debug "$bb" timeout 15 /usr/lib/systemd/systemd-udevd --daemon >/tmp/daemon 2>&1
/bin/udevadm control --timeout=10 --ping
"$bb" timeout 20 /bin/udevadm trigger --action=add --settle "$dev"
/bin/udevadm info --query=property "$dev" >/tmp/props
$bb grep -Fxq LATTE_GUEST_EVENT=1 /tmp/props
$bb grep -E '^(KEYBOARD_KEY_|MIPAD2_NAVKEYS_)' /tmp/props || :
$bb touch /go
wait "$pid"
echo "NAV_PASS=$mode"
trap - EXIT
$bb poweroff -f
