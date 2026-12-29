#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
tmp=$(mktemp -d -t latte-menu.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
id=12345678-1234-1234-1234-123456789abc
cat > "$tmp/stable" <<'CFG'
menuentry 'Stable' --id mipad2-7215-lpat31-once {
    insmod btrfs
    search --no-floppy --fs-uuid --set=testroot 12345678-1234-1234-1234-123456789abc
    linux ($testroot)/@/var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/vmlinuz root=UUID=12345678-1234-1234-1234-123456789abc rootfstype=btrfs rw rootflags=subvol=@ rootwait console=ttyGS0,115200n8 console=tty0 consoleblank=0 loglevel=4 printk.time=1 log_buf_len=1M nmi_watchdog=1 softlockup_panic=1 hung_task_panic=1 oops=panic panic=15 i915.enable_fbc=0 i915.enable_psr=0 plymouth.enable=0
    initrd ($testroot)/@/var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/initramfs-serial.img
}
CFG
python3 "$here/menu.py" "$tmp/stable" "$id" > "$tmp/trial"
grep -Fq 'module.sig_enforce=1' "$tmp/trial"
grep -Fq '/7.4.0-mipad2-ml1/vmlinuz' "$tmp/trial"
grep -Fq '/7.4.0-mipad2-ml1/initramfs-serial.img' "$tmp/trial"
cat "$tmp/stable" "$tmp/trial" > "$tmp/both"
grub-script-check "$tmp/both"
reject() {
    if python3 "$here/menu.py" "$@" >/dev/null 2>&1; then echo 'Invalid trial accepted' >&2; exit 1; fi
}
reject "$tmp/both" "$id"
reject "$tmp/stable" 22345678-1234-1234-1234-123456789abc
sed 's/subvol=@/subvol=@other/' "$tmp/stable" > "$tmp/changed"
reject "$tmp/changed" "$id"
cat "$tmp/stable" "$tmp/stable" > "$tmp/dup"
reject "$tmp/dup" "$id"
echo 'PASS: GRUB syntax, root match, duplicate, conflicting slot and subvolume checks'
