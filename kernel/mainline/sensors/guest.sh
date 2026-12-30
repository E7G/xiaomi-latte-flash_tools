#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
# PID 1 in the diskless VM. Never call udevadm test on the host.
set -eu
[ "$$" = 1 ] && [ -f /latte-iio-guest ] || exit 2
bb=/bin/busybox
trap 'echo "IIO_FAILURE=$?"; $bb poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
$bb mount -t devtmpfs devtmpfs /dev
test -d /sys/firmware/efi
read -r mode product < /latte-iio-guest
echo "IIO_BEGIN=$mode:$product:$($bb uname -r)"
/hub "$product" &
pid=$!
for i in $($bb seq 100); do
    set -- /sys/bus/iio/devices/iio:device*/name
    [ "$#" = 5 ] && break
    $bb sleep 0.1
done
[ "$#" = 5 ]
# Exercise the real installer against the disposable guest /etc only.
rule=78-mipad2-accel.rules
target=/etc/udev/rules.d/$rule
setup() { "$bb" sh /source/accel.sh "$1"; }
for cmd in cat chmod dirname grep id ln mktemp readlink rm sha256sum; do
    "$bb" ln -s busybox "/bin/$cmd"
done
case "$mode" in
    stock|compass)
        setup check
        [ ! -e "$target" ]
        setup install
        "$bb" cmp "/source/$rule" "$target"
        [ "$($bb stat -c %a "$target")" = 644 ]
        setup install
        setup remove
        [ ! -e "$target" ]
        echo custom > "$target"
        if setup install || setup remove; then exit 1; fi
        [ "$($bb cat "$target")" = custom ]
        "$bb" rm "$target"
        setup install ;;
    ml2)
        setup install
        [ ! -e "$target" ] ;;
    *)
        if setup install; then exit 1; fi
        [ ! -e "$target" ] ;;
esac
echo "IIO_SETUP=$mode:$product"
# Also verify the rule itself on excluded machines/ML2, independent of setup.
[ -e "$target" ] || "$bb" cp "/source/$rule" "$target"
matrix='1,0,0;0,1,0;0,0,-1'
motion='-1,0,0;0,1,0;0,0,-1'
existing='0,1,0;1,0,0;0,0,1'
check_udev() {
    /usr/bin/udevadm test --action="$1" "$device" >/tmp/test 2>&1 || {
        $bb tail /tmp/test; exit 1;
    }
    got=$($bb sed -n 's/^[[:space:]]*ACCEL_MOUNT_MATRIX=//p' /tmp/test)
    echo "IIO_UDEV=$name:$1:$got"
    [ "$got" = "$2" ]
}
for file in "$@"; do
    device=$($bb dirname "$file")
    cd "$device"
    read -r name <name
    expect=''
    case "$name" in
        accel_3d)
            [ "$($bb cat ../modalias)" = platform:HID-SENSOR-200073 ]
            [ "$($bb cat in_accel_x_raw)" = -321 ]
            [ "$($bb cat in_accel_y_raw)" = 654 ]
            [ "$($bb cat in_accel_z_raw)" = -987 ]
            [ "$($bb cat in_accel_scale)" = 0.009806650 ]
            expect=$matrix
            ;;
        gravity)
            [ "$($bb cat in_gravity_x_raw)" = -321 ]
            expect=$matrix
            ;;
        gyro_3d)
            [ "$($bb cat in_anglvel_y_raw)" = 654 ]
            expect=$motion
            ;;
        magn_3d)
            expect=$motion
            read -r scale <in_rot_scale
            read -r heading <in_rot_from_north_magnetic_tilt_comp_raw
            [ "$heading" = 12345 ]
            [ "$($bb cat in_magn_z_raw)" = -987 ]
            [ "$($bb cat in_magn_scale)" = 0.001000000 ]
            echo "IIO_COMPASS=$heading:$scale"
            if [ "$mode" = ml2 ] || [ "$mode" = compass ]; then
                [ "$scale" = 0.010000000 ]
            else
                [ "$scale" = 1.000000000 ]
            fi
            ;;
        als)
            [ "$($bb cat in_illuminance_raw)" = 420 ]
            [ "$($bb cat in_illuminance_scale)" = 1.000000000 ]
            ;;
        *) exit 1 ;;
    esac
    actual=''
    for f in *mount_matrix; do
        [ -f "$f" ] || continue
        actual=$($bb tr -d '[:space:]' <"$f")
        [ -n "$actual" ]
    done
    echo "IIO_DEVICE=$name:$actual"
    [ "$mode" = ml2 ] || expect=''
    [ "$expect" = "$actual" ]
    if [ "$name" = accel_3d ]; then
        if [ "$mode" = stock ] || [ "$mode" = compass ]; then
            check_udev add "$matrix"
        else
            check_udev add ''
        fi
        check_udev change "$existing"
    else
        check_udev add ''
    fi
done
kill -0 "$pid"
echo "IIO_PASS=$mode:$product"
trap - EXIT
$bb poweroff -f
