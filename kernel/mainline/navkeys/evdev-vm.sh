# SPDX-License-Identifier: GPL-2.0-only
# Shared by the released-kernel matrix and local TG2 tests, inside $work.
. "$here/stage-udev.sh"
install -m755 "$here/guest.sh" root/init
gcc -std=gnu11 -Wall -Wextra -Werror -static -march=x86-64 -O2 "$here/keys.c" -o root/keys
sha256sum "$rules"/* root/source/* root/usr/lib/udev/hwdb.d/* > "$out/tested.sha256"
udevadm --version > "$out/systemd-version"

firm=${OVMF_DIR:-/usr/share/edk2/x64}
args=()
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
cat > raw <<'RAW'
BEZEL_16=125,31,-125,-31
BEZEL_29=29,1,-29,-1
BEZEL_2a=14,-14
RAW
cat > mapped <<'MAPPED'
BEZEL_16=139,-139
BEZEL_29=125,-125
BEZEL_2a=158,-158
MAPPED
boot() {
    local image=$1 model=$2 rule=$3 log="$out/$1-$2.log"
    local kernel=$image
    if [[ $image == baseline ]]; then kernel=ml2; fi
    if [[ $image == only74 ]]; then kernel=lpat31; fi
    local release="7.4.0-mipad2-$kernel"
    if [[ $kernel == arch ]]; then release=7.3.11-arch1-2; fi
    if [[ $kernel == lpat31 ]]; then release=7.2.15-mipad2-integrated-lpat31; fi
    echo "$image-$model" > root/latte-nav-guest
    (cd root; find . -print0 | sort -z | cpio --quiet --owner=0:0 -0 -o -H newc | gzip -1 > ../rd.gz)
    cp "$firm/OVMF_VARS.4m.fd" vars.fd
    timeout 100s qemu-system-x86_64 "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,movbe=on,rdrand=on -m 1024 -smp 1 -nodefaults -display none \
        -serial stdio -monitor none -nic none -no-reboot \
        -smbios "type=1,manufacturer=Xiaomi Inc,product=$model" \
        -drive "if=pflash,format=raw,readonly=on,file=$firm/OVMF_CODE.4m.fd" \
        -drive if=pflash,format=raw,file=vars.fd -kernel "$kernel" -initrd rd.gz \
        -append 'console=ttyS0,115200 panic=1 loglevel=5' </dev/null 2>&1 | tr -d '\r' > "$log"
    if grep -E 'NAV_FAIL|Kernel panic|Oops:|BUG:|WARNING: CPU:' "$log" ||
       ! grep -Fxq "NAV_PASS=$image-$model" "$log"; then
        tail -25 "$log"
        exit 1
    fi
    {
        echo "NAV_RELEASE=$release"
        echo BEZEL_STAGE=0
        cat raw
        if [[ $rule != none ]]; then echo "MIPAD2_NAVKEYS_$rule=1"; fi
        echo BEZEL_STAGE=1
        if [[ $rule != none ]]; then cat mapped; else cat raw; fi
        echo "NAV_PASS=$image-$model"
    } > expected
    grep -E '^(NAV_|BEZEL_|MIPAD2_NAVKEYS_)' "$log" > observed
    diff -u expected observed
    tee -a "$out/result.txt" < observed
}
