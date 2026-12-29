#!/usr/bin/env bash
# Read-only gates for checking a Mi Pad 2 before a side-by-side ML1 trial.
set -Eeuo pipefail
export LC_ALL=C
shopt -s nullglob
require() { local message=$1; shift; "$@" || { printf '%s\n' "$message" >&2; exit 1; }; }
g=/boot/grub
base=7.2.15-mipad2-integrated-lpat31
trial=7.4.0-mipad2-ml1
sid=mipad2-7215-lpat31-once
tid=mipad2-740-ml1-once
old=/var/lib/mipad2-kernel/$base
new=/var/lib/mipad2-kernel/$trial
modules=/usr/lib/modules/$trial
require 'Need a root shell for read-only GRUB and EFI checks' test "$EUID" = 0
require 'Wrong board vendor' test "$(cat /sys/class/dmi/id/sys_vendor)" = 'Xiaomi Inc'
require 'Wrong board model' test "$(cat /sys/class/dmi/id/product_name)" = Mipad2
require 'Not running LPAT31' test "$(uname -r)" = "$base"
boot=$(cat /proc/sys/kernel/random/boot_id)
[[ $boot =~ ^[a-f0-9-]{36}$ ]]
require 'Unexpected root mount' test "$(findmnt -rn -o SOURCE,FSTYPE --mountpoint /)" = '/dev/mmcblk0p2[/@] btrfs'
require 'Unexpected ESP mount' test "$(findmnt -rn -o SOURCE,FSTYPE --mountpoint /boot)" = '/dev/mmcblk0p1 vfat'
uuid=$(findmnt -rn -o UUID --mountpoint /)
[[ $uuid =~ ^[a-f0-9-]{36}$ ]]
vars=(/sys/firmware/efi/efivars/SecureBoot-*)
require 'EFI SecureBoot variable missing or ambiguous' test "${#vars[@]}" = 1
require 'Unexpected EFI SecureBoot variable length' test "$(stat -c %s "${vars[0]}")" = 5
secure=$(od -An -t u1 -j 4 -N 1 "${vars[0]}" | tr -d '[:space:]')
require 'Raw ML1 payload requires the current Secure Boot state to be off' test "$secure" = 0
for f in "$g/grubenv" "$g/custom.cfg" "$g/grub.cfg" "$old/vmlinuz" "$old/initramfs-serial.img"; do
    require "Not a regular boot file: $f" test -f "$f"
    require "Linked boot file: $f" test ! -L "$f"
done
for p in "$new" "$modules"; do
    require "A same-release ML1 slot already exists; do not overwrite it: $p" test ! -e "$p"
    require "A same-release ML1 link already exists: $p" test ! -L "$p"
done
for id in "$tid" mipad2-7215-r36-once mipad2-7215-r90-once mipad2-7215-r91-once mipad2-7215-r92-once mipad2-7215-r93-once mipad2-7215-r94-once; do
    if grep -Fq -- "$id" "$g/custom.cfg" "$g/grub.cfg"; then
        printf 'Another or retained trial must be withdrawn first: %s\n' "$id" >&2
        exit 12
    else
        test "$?" = 1
    fi
done
before=$(sha256sum "$g/grubenv" "$g/custom.cfg" "$g/grub.cfg")
state=$(grub-editenv "$g/grubenv" list)
grep -Fxq "saved_entry=$sid" <<< "$state"
grep -Fxq next_entry= <<< "$state"
for unit in serial-getty@ttyGS0.service mipad2-test-no-idle.service; do
    require "Required recovery unit inactive: $unit" systemctl is-active --quiet "$unit"
done
require 'USB gadget is not configured' test "$(cat /sys/class/udc/dwc3.0.auto/state)" = configured
require 'Charger is offline' test "$(cat /sys/class/power_supply/bq25890-charger-0/online)" = 1
battery=$(cat /sys/class/power_supply/bq27520-0/capacity)
[[ $battery =~ ^[0-9]+$ ]] || { echo 'Invalid battery percentage' >&2; exit 1; }
require 'Battery must be at least 50%' test "$battery" -ge 50
require 'RTC wakealarm is armed' test -z "$(cat /sys/class/rtc/rtc0/wakealarm)"
require 'Pacman transaction in progress' test ! -e /var/lib/pacman/db.lck
require 'Root requires more than 512 MiB free' test "$(df -B1 --output=avail / | tail -1)" -gt 536870912
require '/run requires more than 192 MiB free' test "$(df -B1 --output=avail /run | tail -1)" -gt 201326592
grub-script-check "$g/grub.cfg"
grub-script-check "$g/custom.cfg"
for name in vmlinuz initramfs-serial.img; do
    timeout 35s grub-fstest /dev/mmcblk0p2 cmp "/@$old/$name" "$old/$name"
    printf 'LPAT31_GRUB_READBACK=%s\n' "$name"
done
require 'GRUB state changed while reading' test "$before" = "$(sha256sum "$g/grubenv" "$g/custom.cfg" "$g/grub.cfg")"
require 'Boot ID changed while reading' test "$(cat /proc/sys/kernel/random/boot_id)" = "$boot"
printf '%s\n' "$before" "$state" "ML1_PREFLIGHT_BOOT_ID=$boot" "ML1_PREFLIGHT_ROOT_UUID=$uuid" \
    "SECURE_BOOT=$secure" "BATTERY_PERCENT=$battery" 'ML1_READ_ONLY_PREFLIGHT=pass'
