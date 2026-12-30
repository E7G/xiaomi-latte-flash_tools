#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
[[ $EUID != 0 && $# == 1 ]]
umask 077
src=$(realpath -e "$1")
here=$(dirname "$(realpath -e "$0")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
files=(Makefile drivers/hid/i2c-hid/i2c-hid-core.c drivers/acpi/x86/utils.c drivers/platform/x86/x86-android-tablets/{core,dmi,other}.c
    drivers/acpi/video_detect.c drivers/mfd/intel_soc_pmic_chtwc.c
    drivers/staging/media/atomisp/pci/atomisp_csi2_bridge.c drivers/power/supply/bq27xxx_battery.c)
mkdir src
for f in "${files[@]}";do install -Dm644 "$src/$f" "src/$f";done
(cd src;sha256sum "${files[@]}") > original
profiles=(bluetooth anf1 discharge bluetooth-anf1 bluetooth-discharge anf1-discharge
          bluetooth-anf1-discharge)
profiles+=("${profiles[@]/%/-exact}" exact)
profiles+=("${profiles[@]/%/-frames}" frames)
[[ ${#profiles[@]} == 31 ]]
profiles+=(discharge-anf1-bluetooth exact-discharge-anf1-bluetooth frames-exact-discharge-anf1-bluetooth)
for profile in "${profiles[@]}"; do
    IFS=- read -ra features <<< "$profile"
    bash "$here/compose.sh" src "$profile" "${features[@]}" > "$profile.log"
    (cd "$profile";sha256sum -c SHA256SUMS)
    (cd src;sha256sum -c ../original)
done
diff -r bluetooth-anf1-discharge discharge-anf1-bluetooth
echo '1dc4ad567e8258c8aee358664d00e340dd66914863959f9938768522092a80eb  bluetooth-anf1-discharge/mipad2.patch' | sha256sum -c -
diff -r bluetooth-anf1-discharge-exact exact-discharge-anf1-bluetooth
echo '27b26970e296c5c793e70aa71b55234b2f146efa346d0b23e77dcea5d55ca11c  bluetooth-anf1-discharge-exact/mipad2.patch' | sha256sum -c -
echo '8805d9538a980e397325f858c48f75a24a72464ae7a3136aa84ad9a159ba6be3  exact/mipad2.patch' | sha256sum -c -
diff -r bluetooth-anf1-discharge-exact-frames frames-exact-discharge-anf1-bluetooth
echo '623b3ada2ff9805a7e387b25c2fa07996d45ea19eb451b6419f2515fc4531ff6  bluetooth-anf1-discharge-exact-frames/mipad2.patch' | sha256sum -c -
echo 'bf11b7e4505b332c20f0b116db5d9d38e88a53e8f0d24650e7a8fddb500d9611  frames/mipad2.patch' | sha256sum -c -
reject() {
    if bash "$here/compose.sh" src "$@" > reject.log 2>&1; then exit 1; fi
    [[ ! -e bad && ! -e src/bad ]]
}
reject bad
reject bad unknown
reject bad anf1 anf1
reject bad exact exact
reject bad frames frames
reject src/bad bluetooth
reject bluetooth anf1
ln -s src link
reject link/bad discharge
ln -s missing dangling
reject dangling bluetooth
[[ ! -e missing ]]
(cd src;sha256sum -c ../original)
for f in "${files[@]}"; do
    echo changed >> "src/$f"
    reject bad bluetooth anf1 discharge exact frames
    cp "$src/$f" "src/$f"
done
(cd src;sha256sum -c ../original)
echo 'PASS: 31 profiles, reversed arguments, changed inputs and output guards'
