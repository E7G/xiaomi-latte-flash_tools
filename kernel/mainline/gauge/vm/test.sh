#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Real kernel modules and sysfs on an isolated synthetic fuel gauge only.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 && $(uname -m) == x86_64 ]]
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
source=$(realpath -e "$1")
packages=$(realpath -e "$2")
mkdir -- "$3"
out=$(realpath -e "$3")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,proc,dev,sys,stock,scoped,integrated} sim stock scoped integrated
core=drivers/power/supply/bq27xxx_battery.c
transport=drivers/power/supply/bq27xxx_battery_i2c.c
export GIT_CEILING_DIRECTORIES="$work"
bash "$here/../prepare.sh" "$source" "$work/candidate" | tee "$out/host.log"
(
    cd candidate
    awk '/^diff --git / {keep=($3=="a/drivers/power/supply/bq27xxx_battery.c")} keep' "$here/../../patches/03-power.patch" > full.patch
    cmp full.patch "$here/../discharge.patch"
)
if [[ -r $packages/include/config/kernel.release ]]; then
    version=7.4.0
    k=$packages
    image=$k/arch/x86/boot/bzImage
    echo "7ac7584accdd9ded4780b4fc5dd136abac367d50f6b3df964f0e2273557b4ccc  $source/$core" | sha256sum -c -
    before=4f255c1b9c47454873fb4216a7d91062582e3c7b42cda6346d696c9e2eaed660
    after=59319458bdcf6e0e36c9c0c87d822ec680d4848e61e24d2492d5b7b6b01b07b1
else
    . "$here/../../touch/vm/arch.sh"
    echo "47fb68458ddbfa68fedc906b2317556b8686896c433393fbfcec0c5936a58908  $source/$core" | sha256sum -c -
    before=bfe57a8dd9fc1634ff49ef1a0af40dd5b47252063a34d8a48409de668732c1c1
    after=c7a22777479078e94e4f027e1c2fefad27ccd3c8e52e5460667d7374b6d6e4d3
    for name in bq27xxx_battery bq27xxx_battery_i2c; do
        bsdtar -xOf "$packages/linux-$pkgver" "usr/lib/modules/$version/kernel/drivers/power/supply/$name.ko.zst" |
            zstd -dc > "root/stock/$name.ko"
    done
fi
[[ $(cat "$k/include/config/kernel.release") == "$version" ]]
install -m644 "$source/$transport" "candidate/$transport"
echo "$before  candidate/$transport" | sha256sum -c -
(cd candidate; git apply --include="$transport" "$here/../../patches/03-power.patch")
echo "$after  candidate/$transport" | sha256sum -c -
cp "$here"/{gauge.c,sim.h} sim/
echo 'obj-m := gauge.o' > sim/Makefile
kbuild() { make -s -C "$k" M="$work/$1" W=1 modules; }
kbuild sim
cp sim/gauge.ko root/
if [[ $version == 7.4.0 ]]; then
    grep -qx '# CONFIG_BATTERY_BQ27XXX is not set' "$k/.config"
    cp "$source/$core" "$source/$transport" stock/
    echo 'obj-m := bq27xxx_battery.o bq27xxx_battery_i2c.o' > stock/Makefile
    kbuild stock
    cp stock/*.ko root/stock/
fi
cp "candidate/$core" scoped/
echo 'obj-m := bq27xxx_battery.o' > scoped/Makefile
kbuild scoped
cp scoped/bq27xxx_battery.ko root/stock/bq27xxx_battery_i2c.ko root/scoped/
cp "candidate/$core" "candidate/$transport" integrated/
echo 'obj-m := bq27xxx_battery.o bq27xxx_battery_i2c.o' > integrated/Makefile
kbuild integrated
cp integrated/*.ko root/integrated/
sha256sum root/*.ko root/*/*.ko > "$out/modules.sha256"
sha256sum < "$image" | sed 's/  -$/  bzImage/' >> "$out/modules.sha256"
install -m755 "$here/guest.sh" root/init
install -m755 "$(command -v busybox)" root/bin/busybox
firm=${OVMF_DIR:-/usr/share/edk2/x64}
if [[ -z ${OVMF_DIR:-} && ! -r $firm/OVMF_CODE.4m.fd ]]; then firm=/usr/share/OVMF; fi
code=$firm/OVMF_CODE.4m.fd
vars=$firm/OVMF_VARS.4m.fd
if [[ ! -r $code ]]; then
    code=$firm/OVMF_CODE_4M.fd
    vars=$firm/OVMF_VARS_4M.fd
fi
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
for mode in tablet model vendor; do
    vendor='Xiaomi Inc'
    model=Mipad2
    case $mode in
       vendor) vendor='Xiaomi Inc Test' ;;
       model) model=Mipad20 ;;
    esac
    echo "$mode" > root/case
    (cd root;find . -print0 |sort -z|cpio --quiet --owner=0:0 -0 -o -H newc|gzip -1 > ../rd.gz)
    cp "$vars" vars.fd
    timeout 90s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on -smp 1 -m 1024 \
        -nodefaults -display none -serial stdio -monitor none -nic none -no-reboot \
        -smbios type=0,vendor=LATTE-GAUGE-TEST -smbios "type=1,manufacturer=$vendor,product=$model" \
        -smbios type=2,product=LATTE-GAUGE-QEMU \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1|tr -d '\r' > "$out/$mode.log"
    grep '^GAUGE_' "$out/$mode.log" >> "$out/result.txt"
    grep -Fx "GAUGE_PASS=$mode" "$out/$mode.log" || { tail -21 "$out/$mode.log";exit 1; }
    if grep -E 'WARNING:|BUG:|Oops:|Kernel panic|Call Trace:|ACPI (BIOS )?Error' "$out/$mode.log";then exit 1;fi
done
echo "36f182f19b22a2f292910780cb330227ffeb0e1a01794c21b5427f180fe57e63  $out/result.txt" | sha256sum -c -
