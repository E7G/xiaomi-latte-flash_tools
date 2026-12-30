#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Read only sysfs metadata. Never read actual_brightness (may perform I/O).
set -eu
export LC_ALL=C
skip() { echo "SKIP: $*" >&2; exit 1; }
[ "$#" = 0 ] || skip 'no arguments'
[ "$(uname -m)" = x86_64 ] &&
[ -r /sys/class/dmi/id/sys_vendor ] && [ -r /sys/class/dmi/id/product_name ] &&
[ "$(cat /sys/class/dmi/id/sys_vendor)" = 'Xiaomi Inc' ] &&
[ "$(cat /sys/class/dmi/id/product_name)" = Mipad2 ] || skip 'not a Mi Pad 2'
awk -F: '
    /^vendor_id[[:space:]]*:/ { vendors++; if ($2 !~ /^[[:space:]]*GenuineIntel$/) bad=1 }
    /^cpu family[[:space:]]*:/ { families++; if ($2+0 != 6) bad=1 }
    /^model[[:space:]]*:/ { models++; if ($2+0 != 76) bad=1 }
    END { exit bad || !vendors || vendors != families || vendors != models }
' /proc/cpuinfo || skip 'not Intel Airmont'
set -- /sys/bus/acpi/devices/LP855600:*
[ "$#" = 2 ] || skip 'expected both BL01 and BL02'
panel=
other=
for p do
    [ "$(cat "$p/hid")" = LP855600 ] || skip 'unexpected HID'
    case "$(cat "$p/path")/$(cat "$p/uid")" in
        '\_SB_.PCI0.I2C2.BL01/1') other=$p ;;
        '\_SB_.PCI0.I2C2.BL02/2') panel=$p ;;
        *) skip 'unexpected ACPI path or UID' ;;
    esac
done
[ -n "$panel" ] && [ -n "$other" ] || skip 'ambiguous nodes'
client=/sys/bus/i2c/devices/i2c-${panel##*/}
[ -L "$client/firmware_node" ] && [ "$(readlink -f "$client/firmware_node")" = "$(readlink -f "$panel")" ] &&
[ "$(readlink -f "$panel/physical_node")" = "$(readlink -f "$client")" ] || skip 'no matching BL02 I2C client; never force enumeration'
driver=$(readlink "$client/driver" 2>/dev/null || :)
for bd in /sys/class/backlight/*; do
    [ -e "$bd" ] || continue
    if [ -L "$bd/device" ] && [ "$(readlink -f "$bd/device")" = "$(readlink -f "$client")" ]; then
        case "${driver##*/}/${bd##*/}" in
            lp855x/lcd-backlight|latte-bl/latte-bl02)
                echo "BOUND: BL02 ${driver##*/} ${bd##*/} (not an optical test)"
                exit 0 ;;
        esac
    fi
done
[ -z "$driver" ] && [ ! -L "$client/driver" ] || skip 'BL02 already has a driver'
for p in /sys/class/backlight/* "$other"/physical_node* "$panel"/physical_node[0-9]*; do
    [ ! -e "$p" ] && [ ! -L "$p" ] || skip 'another backlight or physical node present'
done
[ "$(cat "$panel/status")" = 15 ] && [ "$(cat "$other/status")" = 0 ] || skip 'not Windows-mode firmware'
case "$(uname -r)" in
    *mipad2*) skip 'integrated kernel' ;;
    7.4.0|7.4.0-*|7.4.0+*|7.3.11-arch1-2) ;;
    *) skip 'unqualified kernel' ;;
esac
echo 'CANDIDATE: unbound BL02; module must still verify address, mode and initial brightness'
exit 2
