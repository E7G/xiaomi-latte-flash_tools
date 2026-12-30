#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# No writes, loading, ACPI overrides, rfkill changes or HCI commands.
set -eu
export LC_ALL=C
skip() { echo "SKIP: $*" >&2; exit 1; }
[ "$#" = 0 ] || skip 'no arguments'
[ "$(uname -m)" = x86_64 ] &&
[ "$(cat /sys/class/dmi/id/sys_vendor)" = 'Xiaomi Inc' ] &&
[ "$(cat /sys/class/dmi/id/product_name)" = Mipad2 ] || skip 'not a Mi Pad 2'
awk -F: '
    /^vendor_id[[:space:]]*:/ { vendors++; if ($2 !~ /^[[:space:]]*GenuineIntel$/) bad=1 }
    /^cpu family[[:space:]]*:/ { families++; if ($2+0 != 6) bad=1 }
    /^model[[:space:]]*:/ { models++; if ($2+0 != 76) bad=1 }
    END { exit bad || !vendors || vendors != families || vendors != models }
' /proc/cpuinfo || skip 'not Intel Airmont'
set -- /sys/bus/acpi/devices/BCM2E9C:*
[ "$#" = 1 ] && [ "$(cat "$1/hid")" = BCM2E9C ] &&
[ "$(cat "$1/path")" = '\_SB_.PCI0.URT1.BTH1' ] || skip 'no unique URT1.BTH1 BCM2E9C'
node=$(readlink -f "$1")
sta=$(cat "$node/status") || skip 'raw _STA unavailable'

# status is the *firmware* value even with a kernel quirk. Test binding first.
client=
for p in /sys/bus/serial/devices/*-*; do
    [ -L "$p/firmware_node" ] && [ "$(readlink -f "$p/firmware_node")" = "$node" ] || continue
    [ -z "$client" ] || skip 'multiple serial clients'
    grep -q '^MODALIAS=acpi:BCM2E9C:' "$p/uevent" || skip 'unexpected serial modalias'
    client=$(readlink -f "$p")
done
if [ -n "$client" ]; then
    driver=$(readlink "$client/driver" 2>/dev/null || :)
    echo "ENUMERATED: BCM2E9C raw_STA=$sta; do not add an ACPI override"
    [ "${driver##*/}" = hci_uart_bcm ] || { echo 'CHECK: hci_uart_bcm not bound'; exit 3; }
    hci=
    for p in /sys/class/bluetooth/hci*; do
        name=${p##*/}
        case "${name#hci}" in ''|*[!0-9]*) continue ;; esac
        [ -L "$p/device" ] && [ "$(readlink -f "$p/device")" = "$client" ] || continue
        [ -z "$hci" ] || skip 'multiple onboard HCI nodes'
        hci=$name
    done
    [ -n "$hci" ] || { echo 'CHECK: no onboard HCI node; inspect firmware and probe logs'; exit 3; }
    echo "BOUND: $hci hci_uart_bcm (not a pairing test)"
    exit 0
fi
[ "$sta" = 0 ] || skip 'firmware does not hide the device'
case "$(uname -r)" in
    *mipad2*) skip 'integrated kernel' ;;
    7.4|7.4.0|7.4.0-*|7.4-*) ;;
    *) skip 'patch only qualified on upstream 7.4' ;;
esac
for p in "$node"/physical_node*; do
    [ ! -e "$p" ] && [ ! -L "$p" ] || skip 'ACPI device already has a physical node'
done
echo 'CANDIDATE: hidden BCM2E9C; verify UART and kernel configuration before applying'
exit 2
