#!/usr/bin/env bash
# Read driver properties only. The private trace instance observes the I2C
# register selects/replies caused by this process; it never owns the bus.
set -euo pipefail
[[ $(</sys/class/dmi/id/product_name) == Mipad2 && $(</sys/class/dmi/id/sys_vendor) == 'Xiaomi Inc' ]]
b=/sys/class/power_supply/bq27520-0
c=/sys/class/power_supply/bq25890-charger-0
u=/sys/class/udc/dwc3.0.auto/state
root=/sys/kernel/tracing/instances
inst=$root/mipad2_gauge_$$
mkdir "$inst"
trap 'rmdir "$inst"' EXIT
echo 0 > "$inst/tracing_on"
for ev in i2c_write i2c_reply; do
 e="$inst/events/i2c/$ev"
 echo "common_pid == $$ && adapter_nr == 0 && addr == 85" > "$e/filter"
 echo 1 > "$e/enable"
done
echo "release=$(uname -r) boot=$(</proc/sys/kernel/random/boot_id)"
echo 1 > "$inst/tracing_on"
for i in 1 2 3; do
 read -r online < "$c/online"; read -r usb < "$u"
 printf 'sample_%d_start\n' "$i" > "$inst/trace_marker"
 read -r status < "$b/status"
 printf 'sample_%d_end\n' "$i" > "$inst/trace_marker"
 read -r after < "$c/online"; read -r usbafter < "$u"; read -r soc < "$b/capacity"
 printf 'sample=%d status=%s capacity=%s online=%s/%s usb=%s/%s\n' "$i" "$status" "$soc" "$online" "$after" "$usb" "$usbafter"
 if [[ $i != 3 ]]; then sleep 2; fi
done
echo 0 > "$inst/tracing_on"
cat "$inst/trace"

