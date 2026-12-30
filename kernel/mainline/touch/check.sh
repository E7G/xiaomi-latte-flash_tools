#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# No module loading or bus probing. Match the linux_latte 7.2 smoke criteria.
set -eu
stop() { echo "SKIP: $*" >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] &&
[ -r /sys/class/dmi/id/sys_vendor ] && [ -r /sys/class/dmi/id/product_name ] &&
[ "$(cat /sys/class/dmi/id/sys_vendor)" = 'Xiaomi Inc' ] &&
[ "$(cat /sys/class/dmi/id/product_name)" = Mipad2 ] || stop 'not a Mi Pad 2'

# sysfs prints space-separated unsigned long words, most significant first.
has_bit() {
    awk -v bit="$2" '
        NR == 1 {
            word = NF - int(bit / 64)
            if (word <= 0 || $word !~ /^[0-9a-fA-F]+$/ || length($word) > 16) next
            pos = length($word) - int((bit % 64) / 4)
            if (pos <= 0) next
            digit = index("0123456789abcdef", tolower(substr($word, pos, 1))) - 1
            for (i = 0; i < bit % 4; i++) digit = int(digit / 2)
            ok = digit % 2
        }
        END { exit !(NR == 1 && ok) }
    ' "$1"
}

found=
for event in /sys/class/input/event[0-9]*; do
    input=$(readlink -f "$event/device") || continue
    case "$input" in
        */i2c-FTSC1000/0018:2808:509C.*/input/input[0-9]*|\
        */i2c-FTSC1000:00/0018:2808:509C.*/input/input[0-9]*) ;;
        *) continue ;;
    esac
    driver=$(readlink "$input/../../driver") || continue
    [ "${driver##*/}" = hid-multitouch ] || continue
    case "$(cat "$input/phys")" in i2c-FTSC1000|i2c-FTSC1000:00) ;; *) continue ;; esac
    has_bit "$input/properties" 1 && has_bit "$input/capabilities/key" 330 &&
    has_bit "$input/capabilities/abs" 47 && has_bit "$input/capabilities/abs" 53 &&
    has_bit "$input/capabilities/abs" 54 || continue
    [ -z "$found" ] || stop 'ambiguous direct touch nodes'
    found=/dev/input/${event##*/}
done
if [ -n "$found" ] && [ -c "$found" ]; then
    echo "PRESENT: $found (direct MT capabilities only; do not add a second client)"
    exit 0
fi
case "$(uname -r)" in
    *mipad2*) stop 'integrated kernel' ;;
    7.3.11-arch1-2|7.4|7.4.*|7.4-*) ;;
    *) stop 'expected stock 7.4 or Arch 7.3.11-arch1-2' ;;
esac
for entry in /sys/bus/i2c/devices/i2c-FTSC1000* /sys/module/latte_touch; do
    [ ! -e "$entry" ] || stop "already registered: $entry"
done
set -- /sys/bus/acpi/devices/FTSC1000:*
[ "$#" = 1 ] && [ -r "$1/status" ] && [ "$(cat "$1/status")" = 0 ] ||
    stop 'no unique hidden FTSC1000'
case "$(cat "$1/path")" in
    '\_SB_.PCI0.I2C6.'????) ;;
    *) stop 'unexpected ACPI path' ;;
esac
controller=$(cat "$1/path")
for alt in /sys/bus/acpi/devices/ATML1000:* /sys/bus/acpi/devices/FTSC0001:*; do
    [ -e "$alt" ] || continue
    path=$(cat "$alt/path") || stop 'cannot identify alternate touchscreen'
    [ "${path%.*}" = "${controller%.*}" ] || continue
    [ "$(cat "$alt/status")" = 0 ] || stop "shared touchscreen GPIOs: $path"
done
bus=
for entry in /sys/bus/i2c/devices/i2c-[0-9]*; do
    [ -r "$entry/../firmware_node/path" ] || continue
    [ "$(cat "$entry/../firmware_node/path")" = "${controller%.*}" ] || continue
    [ -z "$bus" ] || stop 'ambiguous I2C6 adapter'
    bus=${entry##*-}
done
[ -n "$bus" ] || stop 'I2C6 adapter not found'
for addr in 38 4a 4b; do
    [ ! -e "/sys/bus/i2c/devices/$bus-00$addr" ] || stop "touchscreen address 0x$addr already occupied"
done
echo "CANDIDATE: hidden FTSC1000 on i2c-$bus; kernel must still check address, GPIO and IRQ"
exit 2
