#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Test a real evdev reader and systemd-udevd in guests, never on the host.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && ( $# == 4 || $# == 6 || $# == 7 ) ]] || {
    echo 'usage: bash test-vm.sh ML1_ZIP ML2_ZIP LPAT31_TAR_ZST NEW_OUTPUT [MAP1_ZIP ARCH_PKG [AUD1_BZIMAGE]]' >&2
    exit 2
}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
sh -n "$here/navkeys.sh"
sh -n "$here/guest.sh"
mkdir -- "$4"
out=$(realpath -e -- "$4")
work=$(mktemp -d -t latte-nav.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cp --reflink=auto -- "$1" "$work/ml1.zip"
cp --reflink=auto -- "$2" "$work/ml2.zip"
cp --reflink=auto -- "$3" "$work/lpat31.tar.zst"
extra=0
if (( $# >= 6 )); then
    extra=1
    cp --reflink=auto -- "$5" "$work/map1.zip"
    cp --reflink=auto -- "$6" "$work/linux.pkg.tar.zst"
fi
if (( $# == 7 )); then
    cp --reflink=auto -- "$7" "$work/aud1"
fi
cd "$work"
if (( $# == 7 )); then
    echo 'ce4c40968c62b02dff53ea6307e89771230e76b25e3263865f16288a17a183a5  aud1' | sha256sum -c -
fi
sha256sum -c - <<'SHA'
6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c  ml1.zip
e7fd4e4c252bceb7881e2d2bd9923ad4683d871cf7600fbc9ca0ca6d8770df0d  ml2.zip
6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1  lpat31.tar.zst
SHA
python3 -IB - <<'PY'
import zipfile

for image, path in [('ml1', 'arch/slot/vmlinuz'), ('ml2', 'vm/slot/vmlinuz')]:
    with zipfile.ZipFile(image + '.zip') as z, open(image, 'xb') as f:
        f.write(z.read(path))
PY
tar --zstd -xOf lpat31.tar.zst ./var/lib/mipad2-kernel/7.2.15-mipad2-integrated-lpat31/vmlinuz > lpat31
sha256sum -c - <<'SHA'
358e6413736bbbcf8f44c1a750b433605e042047c2bcf6408209d3a02621673d  ml1
37a3c98f6c9259265d0f5c839bf2224a0493a0f2fef10848a17bba5382a2f069  ml2
b6dc61cae805acc46396af2bd718bd5cd95eafd48535aad9738ae4c0a3369bca  lpat31
SHA

if (( extra )); then
    sha256sum -c - <<'SHA'
910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9  map1.zip
a26197d0d41e819ac89554e80f9383137c5e7e8441145ac5bd81e28d14beec82  linux.pkg.tar.zst
SHA
    python3 -IB -c 'import zipfile; open("map1","xb").write(zipfile.ZipFile("map1.zip").read("vm/slot/vmlinuz"))'
    base=usr/lib/modules/7.3.11-arch1-2
    tar --zstd -xf linux.pkg.tar.zst "$base/vmlinuz" "$base/kernel/drivers/hid/"{uhid,hid-multitouch}.ko.zst
    cp "$base/vmlinuz" arch
    sha256sum -c - <<SHA
4c0ffbea2b94335236f6c7f2cd9ecfbb584efa155f9b3b79951b038cf70458c5  map1
9a11541559fae300004c654b53be8e4ce95555870b36f5068267eb94cad45d19  arch
82c23268287f7f7f5cd97c020d633f2695f402185c836368088f8c4fefe2d49d  $base/kernel/drivers/hid/uhid.ko.zst
75d7c76638dc0ff48cdecc80fd067def821d35a647a79b2b26ace92c21eba22d  $base/kernel/drivers/hid/hid-multitouch.ko.zst
SHA
fi
. "$here/evdev-vm.sh"
sha256sum ml1 ml2 lpat31 >> "$out/tested.sha256"
boot baseline Mipad2 none
boot ml2 Mipad2 74
boot ml1 Mipad2 74
boot lpat31 Mipad2 72
boot ml2 Mipad20 none
boot only74 Mipad2 none

if (( extra )); then
    boot map1 Mipad2 74
    boot map1 Mipad20 none
    if (( $# == 7 )); then
        sha256sum aud1 >> "$out/tested.sha256"
        boot aud1 Mipad2 74
        boot aud1 Mipad20 none
    fi
    for module in uhid hid-multitouch; do
        zstd -dc "$base/kernel/drivers/hid/$module.ko.zst" > "root/$module.ko"
    done
    sha256sum map1 arch root/*.ko >> "$out/tested.sha256"
    boot arch Mipad2 74
    boot arch Mipad20 none
fi
