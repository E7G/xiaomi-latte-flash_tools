#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only temporary GPT/ESP/Btrfs files. No host devices, firmware or boot entries.
set -Eeuo pipefail
umask 077
export LC_ALL=C
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
vm=$here/../tablet/vm
case "$#:${4:-}" in
    3:) systemd_test=0 ;;
    4:--systemd) systemd_test=1; [[ $EUID != 0 ]] ;;
    *) echo "usage: $0 SLOT LPAT31 OUT | $0 PINNED_ZIP LPAT31 OUT --systemd" >&2; exit 2 ;;
esac
slot=$(realpath -e "$1")
lp=$(realpath -e "${2:?LPAT31 archive}")
mkdir "${3:?new evidence directory}"
out=$(realpath -e "$3")
work=$(mktemp -d -t ml1-grub.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
if ((systemd_test)); then
    python3 -I -B "$vm/unpack.py" "$slot" | tee "$out/verified.txt"
    slot=$work/lab/arch/slot
fi
(cd "$slot"; sha256sum --quiet -c SHA256SUMS; sha256sum vmlinuz initramfs-serial.img) > "$out/tested.sha256"
ml1=7.4.0-mipad2-ml1
stable=7.2.15-mipad2-integrated-lpat31
sid=mipad2-7215-lpat31-once
tid=mipad2-740-ml1-once
uuid=133317a7-4bbc-4083-8d38-a5e4dbece330
mkdir -p fit/"@"/var/lib/mipad2-kernel/"$ml1" fit/"@"/var/lib/mipad2-kernel/"$stable"
path="fit/@/var/lib/mipad2-kernel"
cp "$slot/vmlinuz" "$slot/initramfs-serial.img" "$path/$ml1/"
(cd "$path/$ml1"; sha256sum --quiet -c "$out/tested.sha256")
printf '%s  %s\n' 6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1 "$lp" | sha256sum -c -
tar --zstd -xOf "$lp" "./var/lib/mipad2-kernel/$stable/vmlinuz" > "$path/$stable/vmlinuz"
sha256sum "$path/"*/vmlinuz > "$out/images.sha256"
# Same ML1 initramfs that would be staged. The fallback only tests its
# actual kernel reaching PID 1, not the installed LPAT31 userspace.
root=fit/@
mkdir -p stable-root/{dev,proc,sys}
size=224
mkfs=(mkfs.btrfs)
args=(-no-reboot -smbios type=1,manufacturer=CodexFixture,product=Mipad2)
if ((systemd_test)); then
    bash "$vm/make-root.sh" "$out"
    size=768
    mkfs=(unshare -Ur mkfs.btrfs)
    args=(-smbios "type=1,manufacturer=Xiaomi Inc,product=Mipad2")
else
    mkdir -p "$root"/{dev,sys,proc,run,etc,usr/bin,usr/lib,sbin,tmp}
    printf 'NAME=ML1-test\nID=ml1-test\n' > "$root/usr/lib/os-release"
    ln -s ../usr/lib/os-release "$root/etc/os-release"
    touch "$root/ML1-ROOT-AT"
    gcc -Os -static -Wall -Wextra -Werror -march=x86-64 "$here/switch-root.c" -o "$root/sbin/init"
fi
gcc -Os -static -Wall -Wextra -Werror -march=x86-64 "$here/fallback.c" -o stable-root/init
(cd stable-root; find . -print0 | sort -z | cpio --quiet -o --null -H newc --owner=0:0 | gzip -1) > "$path/$stable/initramfs-serial.img"
cat > grub.cfg <<'GRUB'
insmod serial
serial --unit=0 --speed=115200
terminal_input serial
terminal_output serial
search --no-floppy --file --set=envroot /mipad2-ml1-fixture
load_env -f "($envroot)/grub/grubenv"
set default="$saved_entry"
if [ -n "$next_entry" ]; then
    set trial_entry="$next_entry"
    set next_entry=
    if save_env -f "($envroot)/grub/grubenv" next_entry; then
        echo QUAL_ONE_SHOT_CONSUMED=1
        set default="$trial_entry"
    else
        echo QUAL_GRUBENV_WRITE_FAILED=1
    fi
fi
set timeout_style=menu
set timeout=0
GRUB
# Reuse the real renderer. Replace the physical serial console only for QEMU.
cat > baseline <<'BASE'
menuentry 'Stable' --id mipad2-7215-lpat31-once {
    insmod btrfs
    search --no-floppy --fs-uuid --set=testroot 133317a7-4bbc-4083-8d38-a5e4dbece330
    linux ($testroot)/@/var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/vmlinuz root=UUID=133317a7-4bbc-4083-8d38-a5e4dbece330 rootfstype=btrfs rw rootflags=subvol=@ rootwait console=ttyGS0,115200n8 console=tty0 consoleblank=0 loglevel=4 printk.time=1 log_buf_len=1M nmi_watchdog=1 softlockup_panic=1 hung_task_panic=1 oops=panic panic=15 i915.enable_fbc=0 i915.enable_psr=0 plymouth.enable=0
    initrd ($testroot)/@/var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/initramfs-serial.img
}
BASE
python3 "$here/../tools/menu.py" baseline "$uuid" > trial
if ((systemd_test)); then
    echo 'source ($envroot)/grub/custom.cfg' >> grub.cfg
    python3 -I -B "$vm/render.py"
    grub-script-check custom.cfg
    cp custom.cfg "$out/"
else
    for entry in trial baseline; do
        sed -e 's/console=ttyGS0,115200n8 console=tty0/console=ttyS0,115200 systemd.log_target=console/' "$entry" >> grub.cfg
    done
fi
truncate -s "${size}M" btrfs.raw
"${mkfs[@]}" -f --nodiscard -U "$uuid" -O ^block-group-tree --subvol rw:@ --compress zstd:3 -r fit btrfs.raw > "$out/btrfs.txt"
for rel in "$ml1" "$stable"; do
    for f in vmlinuz initramfs-serial.img; do
        grub-fstest btrfs.raw cmp "/@/var/lib/mipad2-kernel/$rel/$f" "$path/$rel/$f"
        printf '%s %s\n' "$rel" "$f" >> "$out/grub-btrfs-readback.txt"
    done
done
grub-script-check grub.cfg
cp grub.cfg "$out/grub-fixture.cfg"
grub-mkstandalone -d "${GRUB_DIR:-/usr/lib/grub/x86_64-efi}" -O x86_64-efi --locales= --fonts= --themes= \
    --modules='normal part_gpt fat btrfs search_fs_uuid search_fs_file linux serial loadenv' \
    -o BOOTX64.EFI "boot/grub/grub.cfg=$work/grub.cfg"
grub-editenv grubenv create
grub-editenv grubenv set "saved_entry=$sid" "next_entry=$tid"
grub-editenv grubenv list > "$out/initial.env"
printf '%s\n' 'private VM image' > mipad2-ml1-fixture
truncate -s 80M esp.raw
mkfs.fat -F32 -n ML1TRIAL esp.raw
mmd -i esp.raw ::EFI ::EFI/BOOT
mcopy -i esp.raw BOOTX64.EFI ::EFI/BOOT/BOOTX64.EFI
mmd -i esp.raw ::grub
mcopy -i esp.raw grubenv ::grub/grubenv
if ((systemd_test)); then
    mcopy -i esp.raw grub.cfg ::grub/grub.cfg
    mcopy -i esp.raw custom.cfg ::grub/custom.cfg
fi
mcopy -i esp.raw mipad2-ml1-fixture ::
truncate -s "$((size + 85))M" vm.raw
sgdisk -o -n 1:2048:+80M -t 1:ef00 -n 2:"165888:+${size}M" -t 2:8300 vm.raw > "$out/gpt-create.txt"
sgdisk -p vm.raw > "$out/gpt.txt"
awk '$1==1 && $2==2048{a=1} $1==2 && $2==165888{b=1} END{exit !(a&&b)}' "$out/gpt.txt"
dd if=esp.raw of=vm.raw bs=1M seek=1 conv=notrunc,sparse status=none
dd if=btrfs.raw of=vm.raw bs=1M seek=81 conv=notrunc,sparse status=none
firm=${OVMF_DIR:-/usr/share/edk2/x64}
if [[ -n ${QEMU_DATA:-} ]]; then args+=(-L "$QEMU_DATA"); fi
cp "$firm/OVMF_VARS.4m.fd" vars.fd
guest() {
    local n="$1"
    timeout 270s qemu-system-x86_64 \
        "${args[@]}" -machine q35,accel=tcg \
        -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on,avx=off,avx2=off,bmi1=off,bmi2=off \
        -smp 2 -m 1408 -nodefaults -display none -vga none -serial stdio -monitor none -nic none \
        -drive "if=pflash,format=raw,readonly=on,file=$firm/OVMF_CODE.4m.fd" \
        -drive if=pflash,format=raw,file=vars.fd -device qemu-xhci,id=hc \
        -drive if=none,id=trial,format=raw,file=vm.raw -device usb-storage,bus=hc.0,drive=trial,bootindex=1 \
        < /dev/null > "$out/$n.serial.log" 2>&1
    sed -E $'s/\x1b\\[[0-?]*[ -/]*[@-~]//g' "$out/$n.serial.log" | tr -d '\r' > "$out/$n.clean.log"
    mcopy -i 'vm.raw@@1048576' ::grub/grubenv "$out/$n.grubenv"
    grub-editenv "$out/$n.grubenv" list > "$out/$n.env"
    grep -Fxq "saved_entry=$sid" "$out/$n.env"
    grep -Fxq next_entry= "$out/$n.env"
    if grep -Eq 'QUAL_(GRUBENV_WRITE_FAILED|FAILURE)=|Kernel panic|ML1_SWITCH_ROOT_FAIL|BUG:|Oops:' "$out/$n.clean.log"; then return 19; fi
}
guest first
if ((systemd_test)); then
    bash "$vm/check.sh" "$out"
    exit 0
fi
for mark in QUAL_ONE_SHOT_CONSUMED=1 ML1_SWITCH_ROOT_PASS; do
    grep -Fx "$mark" "$out/first.clean.log"
done
grep -F 'Switching root.' "$out/first.clean.log"
guest second
grep -Fx QUAL_LPAT31_PASS=1 "$out/second.clean.log"
if grep -Eq "QUAL_ONE_SHOT_CONSUMED=1|ML1_SWITCH_ROOT_PASS" "$out/second.clean.log"; then exit 20; fi
test "$(sha256sum < "$out/first.grubenv")" = "$(sha256sum < "$out/second.grubenv")"
printf '%s\n' 'PASS: exact ML1 from Btrfs /@ once, then LPAT31; persistent default unchanged' | tee "$out/result.txt"
