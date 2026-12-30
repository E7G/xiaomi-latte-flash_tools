#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# No host devices, /boot, /var or /sys in the guest.
set -Eeuo pipefail
[[ $EUID != 0 ]] || { echo 'Use an unprivileged Arch account' >&2; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd -P)
zip=$(realpath -e "$1")
case "$(sha256sum < "$zip" | cut -d' ' -f1)" in
    6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c) run=52641390153 ;;
    9882e9a15bd2baa9526e7dac0d7ae2fb19b30c556c49bfe1fed3079296e19069) run=52643884653 ;;
    *) echo "Unrecognized ZIP" >&2; exit 1 ;;
esac
lp=$(realpath -e "$2")
printf '%s  %s\n' 6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1 "$lp" | sha256sum -c -
tmp=$(mktemp -d -t ml1-stage-test.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
tar --zstd -xOf "$lp" ./var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/vmlinuz > "$tmp/stable"
mkdir "$tmp/mainline"
cp -R "$here"/{tools,arch,tablet,SHA256SUMS,patched.sha256} "$tmp/mainline/"
chmod -R go-w "$tmp/mainline"
cat > "$tmp/disk" <<'DISK'
#!/bin/bash
set -eu
work=$(mktemp -d /tmp/fit.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/@/var/lib"
cp -r /var/lib/mipad2-kernel "$work/@/var/lib/"
if [[ -e /run/corrupt ]]; then
    echo bad >> "$work/@/var/lib/mipad2-kernel/7.4.0-mipad2-ml1/vmlinuz"
fi
img=$(mktemp /tmp/ml1-disk.XXXXXXXX)
truncate -s 224M "$img"
mkfs.btrfs -q -f --nodiscard -O ^block-group-tree --subvol rw:@ --compress zstd:3 -r "$work" "$img"
ln -sfn "$img" "$1"
DISK
# Mock only hardware and service boundaries; use actual GRUB and Btrfs tools.
cat > "$tmp/mock" <<'MOCK'
#!/bin/bash
set -eu
case "$(basename "$0"):$*" in
  'systemctl:is-system-running') echo running ;;
  'systemctl:is-active --quiet mipad2-usb-serial.service') ;;
  'systemctl:show -p ActiveState --value waydroid-container.service') echo inactive ;;
  'systemctl:show -p LoadState --value mipad2-ml1-console-return.'*) echo not-found ;;
  'ps:-u user -o comm=') echo systemd; if [[ -e /run/foreground ]]; then echo firefox; fi ;;
  'uname:-r') echo 7.2.15-mipad2-integrated-lpat31 ;;
  'findmnt:-rn -o SOURCE,FSTYPE --mountpoint /') echo '/dev/mmcblk0p2[/@] btrfs' ;;
  'findmnt:-rn -o SOURCE,FSTYPE --mountpoint /boot') echo '/dev/mmcblk0p1 vfat' ;;
  'findmnt:-rn -o FSTYPE --mountpoint /dev/shm') echo tmpfs ;;
  'findmnt:-rn -o UUID --mountpoint /') echo 133317a7-4bbc-4083-8d38-a5e4dbece330 ;;
  'systemctl:is-active --quiet serial-getty@ttyGS0.service'|'systemctl:is-active --quiet mipad2-test-no-idle.service') ;;
  'btrfs:filesystem sync /var/lib/mipad2-kernel') bash /disk /dev/loop778 ;;
  'losetup:--find --show --read-only --direct-io=on /dev/mmcblk0p2')
    touch /run/attached; echo /dev/loop778 ;;
  'losetup:-n --raw -O BACK-FILE,RO,DIO /dev/loop778') echo '/dev/mmcblk0p2 1 1' ;;
  'losetup:-n --raw -O BACK-FILE /dev/loop778') echo /dev/mmcblk0p2 ;;
  'losetup:--detach /dev/loop778')
    unlink /run/attached
    if [[ -e /run/disconnect ]]; then echo disconnected > /sys/class/udc/dwc3.0.auto/state; fi ;;
  *) echo "Unmocked operation: $0 $*" >&2; exit 33 ;;
esac
MOCK
chmod 755 "$tmp/mock"
# Host root is unmapped in an unprivileged user namespace. Provide root-owned
# /usr and /usr/lib in the namespace, with read-only SDK binaries and libraries.
mkdir -p "$tmp/usr/lib/modules" "$tmp/usr/local"
ln -s /sdk/bin "$tmp/usr/bin"
ln -s bin "$tmp/usr/sbin"
ln -s lib "$tmp/usr/lib64"
sdk=$(realpath -e "${ARCH_USR:-/usr}")
for file in "$sdk"/lib/*; do
    name=${file##*/}
    [[ $name == modules ]] || ln -s "/sdk/lib/$name" "$tmp/usr/lib/$name"
done
opts=()
for name in ps uname findmnt systemctl losetup btrfs; do
    opts+=(--ro-bind "$tmp/mock" "/sdk/bin/$name")
done
bwrap --unshare-all --die-with-parent --uid 0 --gid 0 --clearenv \
  --setenv PATH /usr/bin --setenv LC_ALL C --setenv HOME /tmp --setenv RUN_ID "$run" \
  --ro-bind "$sdk" /sdk --ro-bind "$tmp/usr" /usr --tmpfs /usr/local --tmpfs /usr/lib/modules --symlink usr/lib /lib \
  --symlink usr/lib /lib64 --symlink usr/bin /bin --symlink usr/bin /sbin \
  --dev /dev --proc /proc --tmpfs /tmp --tmpfs /run --dir /sys --dir /var --dir /boot \
  --dir /etc --ro-bind "$tmp/mainline" /mainline --ro-bind "$zip" /lab.zip \
  --ro-bind "$tmp/stable" /stable --ro-bind "$tmp/disk" /disk "${opts[@]}" --chdir /tmp -- bash -seu <<'GUEST'
set -o pipefail
chmod 1777 /dev/shm
boot=$(cat /proc/sys/kernel/random/boot_id)
archive=/lab.zip
stable=7.2.15-mipad2-integrated-lpat31
rel=7.4.0-mipad2-ml1
base=/var/lib/mipad2-kernel
new=$base/$rel
mods=/usr/lib/modules/$rel
g=/boot/grub
dmi=/sys/class/dmi/id
usb=/sys/class/udc/dwc3.0.auto
power=/sys/class/power_supply
mkdir -p /etc/systemd/system /usr/local/libexec "$dmi" "$usb" "$power"/{bq25890-charger-0,bq27520-0} /sys/class/rtc/rtc0 \
         /sys/firmware/efi/efivars /run/lock "$base/$stable" "$g"
echo 'Xiaomi Inc' > "$dmi/sys_vendor"
echo Mipad2 > "$dmi/product_name"
echo configured > "$usb/state"
echo 1 > "$power/bq25890-charger-0/online"
echo 85 > "$power/bq27520-0/capacity"
touch /sys/class/rtc/rtc0/wakealarm
printf '\0\0\0\0\0' > /sys/firmware/efi/efivars/SecureBoot-fixture
cp /stable "$base/$stable/vmlinuz"
echo old-initrd > "$base/$stable/initramfs-serial.img"
sed -n "/^cat > baseline <<'BASE'/,/^BASE$/{ /^cat >/d; /^BASE$/d; p; }" \
  /mainline/arch/test-rollback.sh > "$g/custom.cfg"
grep -q 'lpat31-once' "$g/custom.cfg"
echo 'source $prefix/custom.cfg' > "$g/grub.cfg"
# GRUB 2.16 probes the backing name of the private tmpfs before file I/O.
touch /tmpfs /tmp/tmpfs
grub-editenv "$g/grubenv" create
grub-editenv "$g/grubenv" set saved_entry=mipad2-7215-lpat31-once next_entry=
bash /disk /dev/mmcblk0p2
baseline() { sha256sum "$g"/* "$base/$stable"/*; }
before=$(baseline)
trial() { python3 -I -B /mainline/tablet/stage.py --stage-only --boot "$boot" --run "$RUN_ID" "$archive"; }
reject() {
    if trial > /tmp/refused 2>&1; then echo "Unexpected pass: $1"; exit 1; fi
    grep -Fq "$1" /tmp/refused || { cat /tmp/refused; exit 2; }
    test ! -e /run/attached && test ! -e "$new" && test ! -e "$mods" || exit 3
    test "$(baseline)" = "$before" || exit 4
    test -z "$(find /dev/shm -maxdepth 1 -name 'ml1-stage-*' -print -quit)"
    echo "PASS: rejected $1"
}
echo 'MI PAD 4' > "$dmi/product_name"
reject 'Wrong board model'
echo Mipad2 > "$dmi/product_name"
echo 49 > "$power/bq27520-0/capacity"
reject 'Battery must be at least 50%'
echo 50 > "$power/bq27520-0/capacity"
ln -s /missing "$mods"
reject 'same-release ML1 link'
test -L "$mods"
unlink "$mods"
mkdir -p /var/lib/pacman
touch /var/lib/pacman/db.lck
reject 'Pacman transaction in progress'
unlink /var/lib/pacman/db.lck
echo 1 > /sys/class/rtc/rtc0/wakealarm
reject 'RTC wakealarm is armed'
: > /sys/class/rtc/rtc0/wakealarm
printf '\0\0\0\0\1' > /sys/firmware/efi/efivars/SecureBoot-fixture
reject 'Secure Boot state to be off'
printf '\0\0\0\0\0' > /sys/firmware/efi/efivars/SecureBoot-fixture
echo 'menuentry "other" --id mipad2-7215-r95-once { true; }' >> "$g/custom.cfg"
before_conflict=$before
before=$(baseline)
reject 'conflicting trial menu'
sed -i '$d' "$g/custom.cfg"
before=$before_conflict
test "$(baseline)" = "$before"
oldboot=$boot
boot=11111111-1111-4111-8111-111111111111
reject 'not the inspected LPAT31 boot'
boot=$oldboot
archive=/tmp/wrong.zip
echo invalid > "$archive"
reject 'wrong ZIP SHA-256'
archive=/lab.zip
touch /run/corrupt
reject 'grub-fstest'
grep -Fq '/@/var/lib/mipad2-kernel/7.4.0-mipad2-ml1/vmlinuz' /tmp/refused
unlink /run/corrupt
touch /run/disconnect
reject 'changed: udc/dwc3.0.auto/state'
unlink /run/disconnect
echo configured > "$usb/state"
trial
test "$(baseline)" = "$before"
test ! -e /run/attached
test "$(find "$mods" -name '*.ko.zst'|wc -l)" = 37
test "$(stat -c %a "$mods")" = 755
test "$(stat -c %a "$new")" = 755
test -s "$new/receipt.json"
python3 -I -B - "$new" "$mods" "$RUN_ID" <<'PYTHON'
import hashlib, json, pathlib, sys
slot, modules = map(pathlib.Path, sys.argv[1:3])
report = json.loads((slot / "receipt.json").read_bytes())
assert report["run"] == sys.argv[3] and report["hardware_boot_verified"] is False
for tree, name in [(slot, "slot"), (modules, "modules")]:
    actual = {str(p.relative_to(tree)): hashlib.sha256(p.read_bytes()).hexdigest()
              for p in tree.rglob("*") if p.is_file() and p.name != "receipt.json"}
    assert actual == report[name]
print("PASS: independently checked all published file hashes")
PYTHON
grep -q 'module.sig_enforce=1' "$new/grub-entry.cfg"
if trial >/tmp/again 2>&1; then exit 5; fi
grep -F 'same-release ML1 slot' /tmp/again
inspect() { python3 -I -B /mainline/tablet/stage.py --inspect --boot "$boot" --run "$RUN_ID" "$archive"; }
published() { find "$new" "$mods" -type f -exec sha256sum {} + | sort; }
saved=$(published)
inspect > /tmp/status
grep -F ML1_FILES_MATCH /tmp/status
test "$(published)" = "$saved"
bash /mainline/tablet/test-trial.sh "$boot" "$RUN_ID" "$archive"
test "$(baseline)" = "$before" && test "$(published)" = "$saved"
mv "$mods/kernel/fs/autofs/autofs4.ko.zst" /tmp/autofs4.ko.zst
if inspect > /tmp/status 2>&1; then exit 7; fi
grep -F 'unexpected or missing file' /tmp/status
mv /tmp/autofs4.ko.zst "$mods/kernel/fs/autofs/autofs4.ko.zst"
test "$(published)" = "$saved"
# Modify the receipt too. Trust in a local receipt alone must not pass.
echo damaged >> "$new/vmlinuz"
python3 -I -B - "$new" <<'PYTHON'
import hashlib, json, pathlib, sys
slot = pathlib.Path(sys.argv[1])
file = slot / "receipt.json"
data = json.loads(file.read_bytes())
data["slot"]["vmlinuz"] = hashlib.sha256((slot / "vmlinuz").read_bytes()).hexdigest()
file.write_text(json.dumps(data, sort_keys=True, indent=2) + "\n")
PYTHON
damaged=$(published)
if inspect > /tmp/status 2>&1; then exit 6; fi
grep -F 'readback mismatch' /tmp/status
test "$damaged" = "$(published)"
echo 'PASS: inspection rejected altered kernel and rewritten receipt without changing either'
test "$(baseline)" = "$before"
test -z "$(find /dev/shm -maxdepth 1 -name 'ml1-stage-*' -print -quit)"
echo 'PASS: isolated stage, readback failure cleanup, duplicate refusal, LPAT31 + ESP fixture untouched'
GUEST
