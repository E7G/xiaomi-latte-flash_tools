#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Invoked only in test-rollback's private working directory.
set -euo pipefail
root=fit/@
[[ $# == 1 && -d $1 ]]
[[ $EUID != 0 && -d $root/var/lib/mipad2-kernel && ! -e $root/usr && ! -L $root/usr ]]
here=$(cd "$(dirname "$0")" && pwd)
u=${ARCH_USR:-/usr}
umask 022
mkdir "$root/usr"
mkdir -p "$root"/{dev,sys,proc,run,boot,root,etc/systemd/system,usr/local/libexec,usr/bin,usr/lib,tmp,var/tmp}
ln -s usr/bin "$root/bin"
ln -s usr/bin "$root/sbin"
ln -s usr/lib "$root/lib"
ln -s usr/lib "$root/lib64"
ln -s lib "$root/usr/lib64"
ln -s bin "$root/usr/sbin"
bins=(
    systemd-detect-virt rm ldconfig loadkeys setfont bash cat sh init echo readlink systemctl uname mount umount
    modprobe kmod grep stat sed sha256sum findmnt systemd-tmpfiles systemd-sysusers udevadm
    sync lsblk mkdir env cut ls blkid sleep systemd-notify dbus-broker
    dbus-broker-launch systemd-hwdb systemd-machine-id-setup journalctl
    systemd-tty-ask-password-agent systemd-creds
)
for binary in "${bins[@]}"; do
    cp -a "$u/bin/$binary" "$root/usr/bin/"
done
cp -a "$u"/lib/{systemd,udev,os-release,sysusers.d,tmpfiles.d,coreutils} "$root/usr/lib/"
find "$u/lib" -maxdepth 1 -name '*.so*' ! -name 'libLLVM*' ! -name 'libclang*' ! -name 'libicu*' -exec cp -a -t "$root/usr/lib" {} +
cp -a stage/lib/modules "$root/usr/lib/modules"
ln -s ../usr/lib/os-release "$root/etc/os-release"
touch "$root/ML1-ROOT-AT" "$root/etc/machine-id"
echo 'root:x:0:0:root:/root:/bin/sh' > "$root/etc/passwd"
echo 'root:x:0:' > "$root/etc/group"
echo 'LABEL=ML1TRIAL /boot vfat ro,umask=0077 0 0' > "$root/etc/fstab"
units="$root/etc/systemd/system"
install -m 0644 "$here"/{guest-proof.service,mipad2-ml1-return.service,mipad2-ml1-return.timer} "$units/"
install -m 0644 "$here"/mipad2-ml1-return "$root/usr/local/libexec/"
install -m 0644 "$here"/{guest-proof,board-drivers} "$root/"
install -m 0644 ml1-modules "$root/ml1-modules"
cp ml1-modules "$1/ml1-modules"
mkdir "$root/etc/modules-load.d"
echo atomisp_gmin_platform > "$root/etc/modules-load.d/mipad2-camera.conf"
mkdir "$root/var/lib/pacman" "$units/mipad2-ml1-return.timer.d"
printf '[Timer]\nOnActiveSec=\nOnActiveSec=105s\n' > "$units/mipad2-ml1-return.timer.d/test.conf"
# No login, EFI updates or networking in this disposable root.
for mask in systemd-firstboot.service systemd-logind.service systemd-logind-varlink.socket \
            getty.target systemd-networkd.service systemd-resolved.service systemd-boot-update.service; do
    ln -s /dev/null "$units/$mask"
done
mkdir -p "$root/usr/share/dbus-1"/{system-services,system.d} "$root/etc/dbus-1/system.d" "$root/usr/share/dbus-1/services"
mkdir -p "$root/usr/share/kbd"
cp -a /usr/share/kbd/keymaps "$root/usr/share/kbd/"
cp /usr/share/dbus-1/system.conf "$root/usr/share/dbus-1/"
chmod 0755 "$root/usr/bin/mount" "$root/usr/bin/umount"
chmod 1777 "$root/tmp" "$root/var/tmp"
chmod 0755 "$root" "$root/var" "$root/var/lib"
# Check the actual guest loader and library paths, not host ldd or SDK
# environment overrides. A mismatched kmod can otherwise break coldplug.
for bin in /usr/bin/{kmod,bash,systemctl,dbus-broker,findmnt,sha256sum} /usr/lib/systemd/{systemd,systemd-udevd}; do
    if ! env -u LD_LIBRARY_PATH -u LD_PRELOAD unshare -Ur chroot "$root" \
        /lib64/ld-linux-x86-64.so.2 --list "$bin" >/dev/null; then
        echo "Incomplete Arch guest dependencies for $bin; use a matching ARCH_USR" >&2
        exit 1
    fi
done
