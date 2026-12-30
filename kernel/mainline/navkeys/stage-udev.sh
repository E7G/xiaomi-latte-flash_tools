# SPDX-License-Identifier: GPL-2.0-only
# Sourced by both guest builders; all writes are in the temporary initramfs.
mkdir -p root/{dev,proc,sys,run,tmp,bin,usr/bin,etc/udev/rules.d,usr/lib/systemd,usr/lib/udev/{hwdb.d,rules.d}}
install -m755 "$(command -v busybox)" root/bin/busybox
ln -s ../../bin/busybox root/usr/bin/uname
# Arch ships udevadm and systemd-udevd as the same executable.
udev=$(command -v udevadm)
cmp "$udev" /usr/lib/systemd/systemd-udevd
install -m755 "$udev" root/bin/udevadm
ln -s ../../../bin/udevadm root/usr/lib/systemd/systemd-udevd
env -u LD_LIBRARY_PATH ldd "$udev" > deps
if grep -F 'not found' deps; then exit 1; fi
while read -r lib; do
    install -Dm755 "$lib" "root$lib"
done < <(awk '$2 == "=>" && $3 ~ /^\// {print $3} $1 ~ /^\// {print $1}' deps)
test -x root/lib64/ld-linux-x86-64.so.2
install -m644 /usr/lib/udev/hwdb.d/60-keyboard.hwdb root/usr/lib/udev/hwdb.d/
systemd-hwdb --root="$PWD/root" --strict update
rules=root/usr/lib/udev/rules.d
install -m644 /usr/lib/udev/rules.d/60-evdev.rules "$rules/"
install -m644 "$here/../../../device_files/61-mipad2-navkeys-72.rules" "$rules/"
mkdir root/source
install -m644 "$here"/{61-mipad2-navkeys-74.rules,navkeys.sh} root/source/
install -m755 "$(command -v systemd-hwdb)" root/usr/bin/systemd-hwdb
udevadm verify root/source/61-mipad2-navkeys-74.rules
