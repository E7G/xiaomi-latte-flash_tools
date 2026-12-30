#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only use with the fresh local package, never with untrusted archives.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 && $(uname -m) == x86_64 ]]
here=$(dirname "$(realpath -e "$0")")
art=$(realpath -e "$1")
sym=$(realpath -e "$3")
rel=7.4.0-mipad2-aud1
mkdir -- "$2"
out=$(realpath -e "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
python3 -IB "$here/../recipe.py" recipe
(cd "$art"; sha256sum --quiet -c SHA256SUMS)
cmp recipe/SHA256SUMS "$art/recipe.sha256"
cmp recipe/patched.sha256 "$art/patched.sha256"
sh recipe/tools/config.sh "$art/config-$rel" mainline-7.4 > "$out/config-audit.log"
cmp "$art/config-audit.log" "$out/config-audit.log"
python3 -IB recipe/arch/test-pair.py "$art" | tee "$out/pair.log"
python3 -IB recipe/arch/verify-pair.py "$art" | tee -a "$out/pair.log"
mkdir -p stage root/{proc,dev,sys,bin,mnt} fs
tar --zstd --no-same-owner --no-same-permissions -xf "$art/modules-$rel.tar.zst" -C stage
python3 -IB recipe/tools/modules.py "stage/lib/modules/$rel" "$art/module-cert.der" "$rel" > "$out/modules.json"
cmp "$out/modules.json" "$art/modules.json"
check=$here/../../binder/check-versions.py
echo "66ca754a60e210c03eb9cf37dde64fb5af87f664d7b0bbbbd7d14fd6fe75120c  $check" | sha256sum -c -
sed 's/-mipad2-ml2/-mipad2-aud1/g;s/ML2/AUD1/g' "$check" > check-versions.py
mkdir stage/artifacts
cp "$out/modules.json" stage/artifacts/
unset MODPROBE_OPTIONS
python3 -IB check-versions.py "$sym" stage | tee "$out/versions.log"
sha256sum < "$sym" | sed 's/  -$/  Module.symvers/' > "$out/versions.sha256"
depmod -b "$PWD/stage" "$rel"
python3 -IB recipe/arch/test-pci.py "$PWD/stage" | tee "$out/pci.log"
mods=(veth brcmutil cfg80211 brcmfmac
      snd-soc-sdca snd-soc-acpi-intel-sdca-quirks snd-soc-acpi snd-soc-acpi-intel-match
      snd-soc-rl6231 snd-soc-rt5659 snd-soc-sst-cht-bsw-rt5659 snd-intel-dspcfg snd-intel-sdw-acpi
      snd-soc-sst-atom-hifi2-platform snd-intel-sst-core snd-intel-sst-acpi)
for mod in "${mods[@]}"; do
    zstd -dc "$(find "stage/lib/modules/$rel/kernel" -name "$mod.ko.zst")" > "root/$mod.ko"
done
printf '%s\n' "${mods[@]}" > root/order
install -m755 "$(command -v busybox)" root/bin/busybox
install -m755 "$here/signed-init.sh" root/init
echo "$rel" > root/expected-release
echo "$rel" > root/ml2-guest
ipc=$here/../../binder/ipc.c
echo "067a94a535b72924e39277b4f44c383f7596c1449119f0e9994d4c683dd96745  $ipc" | sha256sum -c -
gcc -std=gnu11 -O2 -static -march=x86-64 -Wall -Wextra -Werror "$ipc" -o root/ipc
echo latte-aud1 > fs/marker
truncate -s 128M root/root.btrfs
mkfs.btrfs -q -f -r fs root/root.btrfs
(cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
cp "$here/codec.asl" .
iasl -ve codec.asl > "$out/codec.iasl"
sha256sum root/*.ko root/ipc codec.aml rd.gz > "$out/inputs.sha256"
(cd "$art"; sha256sum "vmlinuz-$rel" "modules-$rel.tar.zst" "config-$rel" module-cert.der) >> "$out/inputs.sha256"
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
for fixture in tablet model; do
    model=Mipad2
    if [[ $fixture == model ]]; then model=Mipad20; fi
    cp "$vars" vars.fd
    log=$out/$fixture.log
    timeout 210s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -acpitable file=codec.aml -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on \
        -smp 2 -m 2048 -nodefaults -display none -serial stdio -monitor none -nic none -no-reboot \
        -smbios type=0,vendor=LATTE-AUDIO-TEST -smbios "type=1,manufacturer=Xiaomi Inc,product=$model" \
        -smbios type=2,product=LATTE-AUDIO-QEMU \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$art/vmlinuz-$rel" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=8 module.sig_enforce=1 printk.time=0' </dev/null 2>&1 | tr -d '\r' > "$log"
    if grep -E 'WARNING:|BUG:|Oops:|Kernel panic|Call Trace:|ACPI (BIOS )?Error|invalid module format|verification failed' "$log"; then exit 1; fi
    {
        printf 'AUD1_MOD=%s\n' "${mods[@]}"
        echo AUD1_BTRFS_OK
        for node in binder hwbinder vndbinder; do echo "ML2_BINDER_V8 $node anbox-$node"; done
        echo ML2_BINDER_IPC_ROUNDTRIP_OK
        echo "AUD1_GUEST=$rel"
    } > expected
    diff -u expected <(grep -E '^(AUD1_|ML2_BINDER_)' "$log")
    # Deliberately omit DSP MMIO. SST creates the machine before requesting
    # resources; the test must stop there and unwind the child device.
    if [[ $fixture == tablet ]]; then
        grep -Fx "Registering platform device 'cht-bsw-rt5659'. Parent at 808622A8:00" "$log"
        grep -Fx 'intel_sst_acpi 808622A8:00: Invalid SHIM base from IFWI' "$log"
        ! grep -Fq 'No matching machine driver found' "$log" || exit 1
    else
        grep -Fx 'intel_sst_acpi 808622A8:00: No matching machine driver found' "$log"
        ! grep -Eq "Registering platform device 'cht-bsw-rt5659'|Invalid SHIM base" "$log" || exit 1
    fi
    echo "AUD1_PASS=$fixture" | tee -a "$out/result.txt"
done
