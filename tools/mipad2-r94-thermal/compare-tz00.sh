#!/usr/bin/env bash
# Only normal sysfs readers. No trip, charge, interrupt or thermal settings.
set -euo pipefail
export LC_ALL=C
s=7.2.15-mipad2-integrated-lpat31
r=7.2.15-mipad2-integrated-r94
release=$(uname -r)
case "$release" in "$s"|"$r") ;; *) exit 5;; esac
[[ $(</sys/class/dmi/id/sys_vendor) == 'Xiaomi Inc' && $(</sys/class/dmi/id/product_name) == Mipad2 ]]
[[ $(</sys/class/udc/dwc3.0.auto/state) == configured && $(</sys/class/power_supply/bq25890-charger-0/online) == 1 ]]
systemctl is-active --quiet mipad2-thermal-guard.service
if [[ $release == "$r" ]]; then [[ $(</sys/module/module/parameters/sig_enforce) == Y ]];fi
shopt -s nullglob
lookup(){
 local tag=$1 z selected=()
 for z in /sys/class/thermal/thermal_zone*; do
  if [[ $(<"$z/type") != "$tag" ]];then continue;fi
  if [[ $tag == acpitz && ! -r $z/device/path ]];then continue;fi
  if [[ $tag == acpitz && $(<"$z/device/path") != '\_TZ_.TZ00' ]];then continue;fi
  selected+=("$z")
 done
 [[ ${#selected[@]} == 1 ]]
 printf '%s\n' "${selected[0]}"
}
tz=$(lookup acpitz)
str2=$(lookup STR2)
adc=$(lookup chtwc-sys2)
str0=$(lookup STR0)
str3=$(lookup STR3)
declare -a critical=()
for t in "$tz"/trip_point_*_type; do
 if [[ $(<"$t") == critical ]]; then critical+=("$(<"${t%_type}_temp")");fi
done
[[ ${#critical[@]} == 1 && ${critical[0]} == 90000 && $(<"$tz/mode") == enabled ]]
boot=$(</proc/sys/kernel/random/boot_id)
echo "release=$release boot=$boot critical_mC=${critical[0]}"
for i in 1 2 3 4 5; do
 lo=$(<"$adc/temp")
 fw=$(<"$tz/temp")
 st2=$(<"$str2/temp")
 st0=$(<"$str0/temp")
 hi=$(<"$adc/temp")
 if cat "$str3/temp" >/dev/null 2>&1; then echo 'STR3 unexpectedly reports a temperature' >&2; exit 4;fi
 for v in "$lo" "$hi" "$fw" "$st2" "$st0";do [[ "$v" =~ ^(0|[1-9][0-9]{0,5})$ ]];done
 # Indoor, awake evidence only: allow small jitter across serial ADC reads.
 ((lo>=10000 && lo<=50000 && hi>=10000 && hi<=50000))
 (( (lo-hi)**2 <= 500**2 && (st2-hi)**2 <= 500**2 && st0>=10000 && st0<=50000 ))
 if [[ $release == "$r" ]];then
   (( fw>=10000 && fw<=50000 && (fw-lo)**2 <= 500**2 && (fw-hi)**2 <= 500**2 ))
 else
   (( fw == 0 ))
 fi
 printf 'sample=%d tz00=%d str2=%d sys2_before=%d sys2_after=%d str0=%d str3=unavailable\n' "$i" "$fw" "$st2" "$lo" "$hi" "$st0"
 if [[ $i != 5 ]];then sleep 1;fi
done
[[ $boot == "$(</proc/sys/kernel/random/boot_id)" && $(</sys/class/udc/dwc3.0.auto/state) == configured ]]
echo TZ00_COMPARISON=pass

