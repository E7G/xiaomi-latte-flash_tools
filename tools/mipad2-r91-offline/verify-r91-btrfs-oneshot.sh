#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export LC_ALL=C
input=$(realpath -e -- "$R91_LPAT31_INPUT")
lab=$(realpath -e -- "$R91_WORK_ROOT")
sdk=$(realpath -e -- "$R91_VM_SDK")
scripts=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ "$sdk" == /dev/shm/mipad2-r91-vm-sdk.???????? && -x "$sdk/usr/bin/qemu-system-x86_64" ]]
out=$(realpath -e -- "${1:?empty proof directory}")
[[ "$out" == "$lab/btrfs" && -z "$(find "$out" -mindepth 1 -maxdepth 1 -print -quit)" ]]
export PATH="$sdk/usr/bin:$PATH"
r91=7.2.15-mipad2-integrated-r91
stable=7.2.15-mipad2-integrated-lpat31
sid=mipad2-7215-lpat31-once
tid=mipad2-7215-r91-once
uuid=133317a7-4bbc-4083-8d38-a5e4dbece330
work=$(mktemp -d /dev/shm/mipad2-r91-btrfs-qemu.XXXXXXXX)
cleanup() {
    local rc=$?
    printf '%s\n' "$rc" > "$out/exit-status"
    [[ "$work" == /dev/shm/mipad2-r91-btrfs-qemu.???????? && $(realpath -e "$work") == "$work" ]]
    find -P "$work" -xdev -depth -delete
}
trap cleanup EXIT
cd "$work"
mkdir -p fit/"@"/var/lib/mipad2-kernel/"$r91" fit/"@"/var/lib/mipad2-kernel/"$stable"
path="fit/@/var/lib/mipad2-kernel"
if (( $# != 5 )); then
    echo 'Pass EMPTY_PROOF_DIRECTORY ARCHIVE ARCHIVE_SHA PACKAGE_SHA KERNEL_SHA' >&2
    exit 2
fi
archive=$(realpath -e -- "$2")
pin=$3; package=$4; imagepin=$5
[[ "$archive" == "$lab/alpm/mipad2-r91-kernel-trial.tar" && ! -L "$archive" ]]
[[ "$pin" =~ ^[0-9a-f]{64}$ && "$package" =~ ^[0-9a-f]{64}$ && "$imagepin" =~ ^[0-9a-f]{64}$ ]]
cp -- "$archive" candidate.tar
cp "$input/mipad2-72-lpat31.tar.zst" fallback.tar.zst
cp "$input/manifest.json" lpat31.json
printf '%s  %s\n' 6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1 fallback.tar.zst | sha256sum -c -
PYTHONPATH="$scripts" python3 -B - "$pin" "$package" "$imagepin" "$stable" "$r91" <<'PY' | tee "$out/input-proof.txt"
import hashlib,json,pathlib,shutil,subprocess,sys,tarfile
from verify_mipad2_trial_bundle import verify
pin,package,imagepin,stable,r91=sys.argv[1:]
root=pathlib.Path("fit/@/var/lib/mipad2-kernel")
receipt=verify(pathlib.Path("candidate.tar"), pin, package, "r91")
assert receipt["kernel_sha256"]==imagepin
assert receipt["source_commit"]=="5cabf350ffed1a1b746a6d1b6058fd15d85acfa0"
print(json.dumps(receipt,sort_keys=True))
with tarfile.open("candidate.tar","r:") as tar:
    for entry in tar:
        if entry.name=="kernel/vmlinuz":
            dest=root/r91/"vmlinuz"
        elif entry.name.startswith("modules/"+r91+"/"):
            dest=pathlib.Path("r91-root/usr/lib")/entry.name
        else:
            continue
        dest.parent.mkdir(parents=True,exist_ok=True)
        with tar.extractfile(entry) as source,dest.open("xb") as f:
            shutil.copyfileobj(source,f)
fm=json.loads(pathlib.Path("lpat31.json").read_text())
assert fm["kernelrelease"]==stable and fm["source_commit"]=="3f4956789e34da213332510246d565920a23578c"
assert fm["all_module_signatures_cryptographically_verified"] is True
wanted=f"var/lib/mipad2-kernel/{stable}/vmlinuz"
with subprocess.Popen(["zstd","-dc","fallback.tar.zst"],stdout=subprocess.PIPE) as proc:
    with tarfile.open(fileobj=proc.stdout,mode="r|") as archive:
        for entry in archive:
            if entry.name.removeprefix("./")==wanted:
                assert entry.isfile() and 1024 < entry.size <= 64*1024**2
                with archive.extractfile(entry) as source,(root/stable/"vmlinuz").open("xb") as f:
                    shutil.copyfileobj(source,f)
    while proc.stdout.read(65536):
        pass
    assert proc.wait()==0
with (root/stable/"vmlinuz").open("rb") as f:
    digest=hashlib.file_digest(f,"sha256").hexdigest()
assert fm["files_sha256"][wanted]==digest
print("LPAT31_KERNEL_SHA256="+digest)
PY
stage_bin() {
    local sysfile="$1" relname="$2" root="$3" libs lib
    cp -L "$sysfile" "$root/usr/bin/$relname"
    libs=$(ldd "$sysfile")
    [[ "$libs" != *'not found'* ]]
    while IFS= read -r lib; do
        [[ -z "$lib" ]] || cp -L "$lib" "$root/usr/lib/${lib##*/}"
    done < <(awk '$2=="=>" && $3 ~ /^\// {print $3} $1 ~ /^\// {print $1}' <<<"$libs")
}
for ram in r91-root stable-root; do
    mkdir -p "$ram"/{usr/bin,usr/lib,sys,dev,proc}
    ln -s usr/lib "$ram/lib"
    ln -s usr/lib "$ram/lib64"
    stage_bin "$sdk/usr/lib/initcpio/busybox" busybox "$ram"
done
stage_bin "$(command -v kmod)" kmod r91-root
stage_bin "$(command -v mount)" mount r91-root
stage_bin "$(command -v tr)" tr r91-root
ln -s kmod r91-root/usr/bin/depmod
ln -s kmod r91-root/usr/bin/modprobe
cat > r91-root/init <<'GUEST'
#!/usr/bin/busybox sh
set -eu
bb=/usr/bin/busybox
trap 'rc=$?; echo "QUAL_FAILURE=$rc"; "$bb" poweroff -f' EXIT
/usr/bin/mount -t proc proc /proc
/usr/bin/mount -t sysfs sysfs /sys
/usr/bin/mount -t devtmpfs devtmpfs /dev
rel=$("$bb" uname -r)
test "$rel" = 7.2.15-mipad2-integrated-r91
echo "QUAL_R91=$rel"
test "$("$bb" cat /sys/module/module/parameters/sig_enforce)" = Y
trace=/sys/kernel/tracing
/usr/bin/mount -t tracefs tracefs "$trace"
test "$("$bb" cat "$trace/events/pmc_atom/pmc_atom_s2idle/enable")" = 0
echo QUAL_PMC_DEFAULT_OFF=1
post=events/pmc_atom/pmc_atom_s2idle_resume
test "$("$bb" cat "$trace/$post/enable")" = 0
for col in d3_sts_0 d3_sts_1 pss s0i3_tmr s0_tmr; do
    "$bb" grep -Eq "field:[^;]*[[:space:]]$col;.*size:4;.*signed:0;" "$trace/$post/format"
done
echo QUAL_PMC_POST_DEFAULT_OFF=1
pss=/sys/module/pmc_atom/parameters/mipad2_pss_read_probe
test "$("$bb" cat "$pss")" = N
test "$("$bb" stat -c %a "$pss")" = 600
echo QUAL_PSS_DEFAULT_OFF=1
/usr/bin/depmod -a "$rel"
for mod in intel-chtwc-adc intel_pmic_chtwc_thermal erofs nft_nat nft_masq nft_chain_nat ov5693 t4ka3 atomisp dw9719 snd_soc_rt5659; do
    /usr/bin/modprobe "$mod"
    loaded=$("$bb" printf '%s' "$mod" | /usr/bin/tr '-' '_')
    "$bb" grep -q "^$loaded " /proc/modules
done
echo QUAL_SIGNED_MODULE_LOADS=11
echo QUAL_R91_PASS=1
trap - EXIT
exec "$bb" poweroff -f
GUEST
cat > stable-root/init <<'GUEST'
#!/usr/bin/busybox sh
set -eu
bb=/usr/bin/busybox
trap 'rc=$?; echo "QUAL_FAILURE=$rc"; "$bb" poweroff -f' EXIT
rel=$("$bb" uname -r)
test "$rel" = 7.2.15-mipad2-integrated-lpat31
echo "QUAL_LPAT31=$rel"
echo QUAL_LPAT31_PASS=1
trap - EXIT
exec "$bb" poweroff -f
GUEST
for n in "r91-root;$r91" "stable-root;$stable"; do
    root=${n%;*}; rel=${n#*;}
    chmod 0755 "$root/init"
    (cd "$root"; find . -print0 | sort -z | cpio --quiet -o --null -H newc --owner=0:0 | gzip -1) > "$path/$rel/initramfs-serial.img"
done
truncate -s 224M btrfs.raw
mkfs.btrfs -f --nodiscard -U "$uuid" -O ^block-group-tree --subvol rw:@ --compress zstd:3 -r fit btrfs.raw > "$out/btrfs.txt"
for rel in "$r91" "$stable"; do
    for f in vmlinuz initramfs-serial.img; do
        grub-fstest btrfs.raw cmp "/@/var/lib/mipad2-kernel/$rel/$f" "$path/$rel/$f"
        printf '%s %s\n' "$rel" "$f" >> "$out/grub-btrfs-readback.txt"
    done
done
cat > grub.cfg <<'GRUB'
insmod serial
serial --unit=0 --speed=115200
terminal_input serial
terminal_output serial
search --no-floppy --file --set=envroot /mipad2-r91-fixture
load_env -f "($envroot)/grubenv"
set default="$saved_entry"
if [ -n "$next_entry" ]; then
    set trial_entry="$next_entry"
    set next_entry=
    if save_env -f "($envroot)/grubenv" next_entry; then
        echo QUAL_ONE_SHOT_CONSUMED=1
        set default="$trial_entry"
    else
        echo QUAL_GRUBENV_WRITE_FAILED=1
    fi
fi
set timeout_style=menu
set timeout=0
GRUB
entry() {
    local rel="$1" id="$2" ident="$3"
    printf "menuentry 'Mi Pad 2 qualified %s' --id %s {\n" "$rel" "$id"
    printf '  insmod btrfs\n  search --no-floppy --fs-uuid --set=testroot %s\n' "$uuid"
    printf '  echo QUAL_GRUB_SELECTED=%s\n' "$ident"
    printf '  linux ($testroot)/@/var/lib/mipad2-kernel/%s/vmlinuz root=UUID=%s rootfstype=btrfs rootflags=subvol=@ console=ttyS0,115200 module.sig_enforce=1 panic=-1 loglevel=5\n' "$rel" "$uuid"
    printf '  initrd ($testroot)/@/var/lib/mipad2-kernel/%s/initramfs-serial.img\n}\n' "$rel"
}
entry "$r91" "$tid" r91 >> grub.cfg
entry "$stable" "$sid" lpat31 >> grub.cfg
grub-script-check grub.cfg
cp grub.cfg "$out/grub-fixture.cfg"
grub-mkstandalone -d "$sdk/usr/lib/grub/x86_64-efi" -O x86_64-efi --locales= --fonts= --themes= \
    --modules='normal part_gpt fat btrfs search_fs_uuid search_fs_file linux serial loadenv' \
    -o BOOTX64.EFI "boot/grub/grub.cfg=$work/grub.cfg"
grub-editenv grubenv create
grub-editenv grubenv set "saved_entry=$sid" "next_entry=$tid"
grub-editenv grubenv list > "$out/initial.env"
printf '%s\n' 'private VM image' > mipad2-r91-fixture
truncate -s 80M esp.raw
mkfs.fat -F32 -n R91TRIAL esp.raw
mmd -i esp.raw ::EFI ::EFI/BOOT
mcopy -i esp.raw BOOTX64.EFI ::EFI/BOOT/BOOTX64.EFI
mcopy -i esp.raw grubenv mipad2-r91-fixture ::
truncate -s 309M vm.raw
sgdisk -o -n 1:2048:+80M -t 1:ef00 -n 2:165888:+224M -t 2:8300 vm.raw > "$out/gpt-create.txt"
sgdisk -p vm.raw > "$out/gpt.txt"
awk '$1==1 && $2==2048{a=1} $1==2 && $2==165888{b=1} END{exit !(a&&b)}' "$out/gpt.txt"
dd if=esp.raw of=vm.raw bs=1M seek=1 conv=notrunc,sparse status=none
dd if=btrfs.raw of=vm.raw bs=1M seek=81 conv=notrunc,sparse status=none
firm="$sdk/usr/share/edk2/x64"
cp "$firm/OVMF_VARS.4m.fd" vars.fd
guest() {
    local n="$1"
    LD_LIBRARY_PATH="$sdk/usr/lib" timeout 135s qemu-system-x86_64 \
        -L "$sdk/usr/share/qemu" -machine q35,accel=tcg \
        -cpu Westmere,family=6,model=76,stepping=3,movbe=on,rdrand=on \
        -smp 2 -m 1408 -nodefaults -display none -vga none -serial stdio -monitor none -nic none -no-reboot \
        -smbios type=1,manufacturer=CodexFixture,product=Mipad2 \
        -drive "if=pflash,format=raw,readonly=on,file=$firm/OVMF_CODE.4m.fd" \
        -drive if=pflash,format=raw,file=vars.fd -drive if=ide,index=0,format=raw,file=vm.raw \
        < /dev/null > "$out/$n.serial.log" 2>&1
    sed -E $'s/\x1b\\[[0-?]*[ -/]*[@-~]//g' "$out/$n.serial.log" | tr -d '\r' > "$out/$n.clean.log"
    mcopy -i 'vm.raw@@1048576' ::grubenv "$out/$n.grubenv"
    grub-editenv "$out/$n.grubenv" list > "$out/$n.env"
    grep -Fxq "saved_entry=$sid" "$out/$n.env"
    grep -Fxq next_entry= "$out/$n.env"
    if grep -Eq 'QUAL_(GRUBENV_WRITE_FAILED|FAILURE)=' "$out/$n.clean.log"; then return 19; fi
}
guest first
for mark in QUAL_GRUB_SELECTED=r91 QUAL_ONE_SHOT_CONSUMED=1 QUAL_SIGNED_MODULE_LOADS=11 QUAL_PMC_DEFAULT_OFF=1 QUAL_PMC_POST_DEFAULT_OFF=1 QUAL_PSS_DEFAULT_OFF=1 QUAL_R91_PASS=1; do
    grep -Fx "$mark" "$out/first.clean.log"
done
guest second
grep -Fx QUAL_GRUB_SELECTED=lpat31 "$out/second.clean.log"
grep -Fx QUAL_LPAT31_PASS=1 "$out/second.clean.log"
if grep -Fq QUAL_ONE_SHOT_CONSUMED=1 "$out/second.clean.log"; then exit 20; fi
test "$(sha256sum < "$out/first.grubenv")" = "$(sha256sum < "$out/second.grubenv")"
printf '%s\n' 'PASS: exact R91 from Btrfs /@ once, then LPAT31; persistent default unchanged' | tee "$out/result.txt"
