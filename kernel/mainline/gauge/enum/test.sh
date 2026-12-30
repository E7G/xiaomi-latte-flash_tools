#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Run only synthetic ACPI on unprivileged QEMU; never use host I2C or PWM.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $(uname -m) == x86_64 ]]
exact=
if [[ $# == 4 && $1 == --exact ]]; then
    exact=$(realpath -e "$2")
    shift 2
fi
[[ $# == 2 ]]
unset KBUILD_OUTPUT KBUILD_EXTMOD KCONFIG_CONFIG KCONFIG_ALLCONFIG LOCALVERSION CROSS_COMPILE
here=$(dirname "$(realpath -e "$0")")
pair=$(realpath -e "$1")
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
if [[ -z $exact ]]; then
    bash "$here/../prepare.sh" "$pair/linux-7.4" "$work/review" > "$out/status-host.log"
    mkdir scoped
    cp review/drivers/power/supply/bq27xxx_battery.c scoped/
    echo 'obj-m := bq27xxx_battery.o' > scoped/Makefile
    make -s -C "$pair/build" M="$work/scoped" W=1 modules
else
    cmp "$pair/build/.config" "$exact/build/.config"
fi
mkdir sim
cp "$here/enum.c" "$here/../vm/sim.h" sim/
echo 'obj-m := enum.o' > sim/Makefile
make -s -C "$pair/build" M="$work/sim" W=1 modules
modules_for() {
    modules=("$work/sim/enum.ko" "$1/build/drivers/leds/led-class.ko"
        "$1/build/drivers/power/supply/"bq27xxx_battery{,_i2c}.ko
        "$1/build/drivers/platform/x86/x86-android-tablets/x86-android-tablets.ko")
}
modules_for "$pair"
if [[ -z $exact ]]; then
    kinds=(stock fixed combined)
    sha256sum "$work/scoped/bq27xxx_battery.ko" "$pair"/{stock,fixed,build/.config} "${modules[@]}" > "$out/inputs.sha256"
else
    kinds=(before exact)
    sha256sum "$pair"/{stock,build/.config} "${modules[@]}" > "$out/inputs.sha256"
fi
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
for kind in "${kinds[@]}"; do
    image=$pair/$kind
    if [[ $kind == combined ]]; then image=$pair/fixed; fi
    modes=(visible hidden)
    if [[ $kind == fixed ]]; then modes+=(model vendor path cid addr speed adapter multi cpu); fi
    if [[ $kind == before ]]; then
        image=$pair/stock
        modes=(near-model near-vendor)
    elif [[ $kind == exact ]]; then
        image=$exact/build/arch/x86/boot/bzImage
        modules_for "$exact"
        sha256sum "$image" "${modules[@]}" >> "$out/inputs.sha256"
        modes=(visible hidden near-model near-vendor pwm-model pwm-vendor)
    fi
    for mode in "${modes[@]}"; do
        name=$kind-$mode
        mkdir -p "$name/root"/{bin,proc,dev,sys}
        cp "${modules[@]}" "$name/root/"
        if [[ $kind == combined ]]; then cp scoped/bq27xxx_battery.ko "$name/root/"; fi
        install -m755 "$here/guest.sh" "$name/root/init"
        install -m755 "$(command -v busybox)" "$name/root/bin/busybox"
        cp "$here/enum.asl" "$name/case.asl"
        (
            cd "$name"
            echo "$kind $mode" > root/case
            vendor='Xiaomi Inc'
            model=Mipad2
            cpu=76
            if [[ $kind == before || $kind == exact ]]; then
                # Keep PWM2 visible in near-* to isolate the board match;
                # hide it separately to test the ACPI override.
                pwm_status=Zero
                if [[ $mode == near-* ]]; then pwm_status=0x0F; fi
                sed -i "/_HID, \"80862289\"/a\\            Name (_STA, $pwm_status)" case.asl
            fi
            if [[ $mode != hidden && $mode != *-* ]];then sed -i 's/Name (OSID, One)/Name (OSID, 2)/' case.asl;fi
            case "$mode" in
                model|near-model|pwm-model) model=Mipad20 ;;
                vendor|near-vendor|pwm-vendor) vendor='Xiaomi Inc Test' ;;
                cpu) cpu=77 ;;
                path) sed -i 's/ANF1/ANF2/' case.asl ;;
                cid) sed -i '/_HID/s/TXN27520/LATX0004/' case.asl ;;
                addr) sed -i 's/0x0055/0x0056/' case.asl ;;
                speed) sed -i 's/400000/100000/' case.asl ;;
                adapter) sed -i 's/PCI0.I2C1"/PCI0.I2C3"/' case.asl ;;
                multi) sed -i '/I2cSerialBus /,+1H; /AddressingMode7Bit/G' case.asl ;;
            esac
            iasl -ve case.asl > "$out/$name.iasl"
            if [[ $mode == visible || $mode == hidden ]]; then
                python3 -IB "$here/resource.py" case.aml
            fi
            cp case.aml "$out/$name.aml"
            (cd root;find . -print0 |sort -z|cpio --quiet --owner=0:0 -0 -o -H newc|gzip -1 > ../rd.gz)
            cp "$vars" vars.fd
            timeout 90s qemu-system-x86_64 "${args[@]}" -acpitable file=case.aml -machine q35,accel=tcg \
                -cpu Westmere,family=6,model=$cpu,stepping=3,movbe=on,rdrand=on -smp 1 -m 1024 \
                -nodefaults -display none -serial stdio -monitor none -nic none -no-reboot \
                -smbios type=0,vendor=LATTE-GAUGE-TEST -smbios "type=1,manufacturer=$vendor,product=$model" \
                -smbios type=2,product=LATTE-GAUGE-QEMU \
                -drive "if=pflash,format=raw,readonly=on,file=$code" \
                -drive if=pflash,format=raw,file=vars.fd -kernel "$image" -initrd rd.gz \
                -append 'console=ttyS0,115200 panic=1 loglevel=7 printk.time=0' </dev/null 2>&1|tr -d '\r' > "$out/$name.log"
            grep -Fx "ENUM_PASS=$kind,$mode" "$out/$name.log" || { tail -18 "$out/$name.log";exit 1; }
            if [[ $kind == stock && $mode == visible ]];then
                grep -Fq 'Failed to register i2c client bq27520 at 0x55 (-16)' "$out/$name.log"
            elif grep -F 'Failed to register i2c client' "$out/$name.log";then exit 1;fi
            if grep -E 'WARNING:|BUG:|Oops:|Kernel panic|Call Trace:|ACPI (BIOS )?Error' "$out/$name.log";then exit 1;fi
            grep '^ENUM_' "$out/$name.log" >> "$out/result.txt"
        )
    done
done
if [[ -n $exact ]]; then
    expected=31133ddf69ada6544f91d9300bbb47e06a6f846c7760bd1239756e519056321f
else
    expected=ebb4d2a7655e73b579add63a25330a908aa6a73a3efe083cb00d576465a490ec
fi
echo "$expected  $out/result.txt" | sha256sum -c -
