#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Disposable clean Arch builder only. Inputs have already passed the TG2 signed tests.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 3 && $(uname -m) == x86_64 ]] || exit 2
here=$(dirname "$(realpath -e "$0")")
pkg=$(realpath -e "$1")
art=$pkg/artifacts
lp=$(realpath -e "$2")
echo "6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1  $lp" | sha256sum -c -
mkdir -- "$3"
out=$(realpath -e "$3")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -IB "$here/arch-lab.py" "$work/recipe"
arch=$work/recipe/arch
cmp "$work/recipe/SHA256SUMS" "$art/recipe.sha256"
cmp "$work/recipe/patched.sha256" "$art/patched.sha256"
(cd "$art"; sha256sum --quiet --strict -c SHA256SUMS)
python3 -IB "$arch/test-pair.py" "$art" | tee "$out/rejected.txt"
bash "$arch/prepare.sh" "$art" "$out/slot" | tee "$out/prepare.log"
bash "$here/../quick/mipad2" config "$art/config-7.4.0-mipad2-tg2" 7.4.0-mipad2-tg2 \
    "$out/slot/initramfs-serial.img" | tee "$out/check.txt"
bash "$arch/test-boot.sh" "$out/slot" "$out/no-udc" no-udc </dev/null
bash "$arch/test-rollback.sh" "$out/slot" "$lp" "$out/rollback" </dev/null
(cd "$art"; sha256sum -c "$out/slot/inputs.sha256")
(cd "$out/slot"
    sha256sum --strict -c SHA256SUMS
    sha256sum --strict -c ../no-udc/tested.sha256
    sha256sum --strict -c ../rollback/tested.sha256)
cmp "$out/slot/vmlinuz" "$art/vmlinuz-7.4.0-mipad2-tg2"
cmp "$out/rollback/first.grubenv" "$out/rollback/second.grubenv"
cmp "$out/rollback/first.env" "$out/rollback/second.env"
diff -u <(printf 'saved_entry=mipad2-7215-lpat31-once\nnext_entry=mipad2-740-tg2-once\n') "$out/rollback/initial.env"
diff -u <(printf 'saved_entry=mipad2-7215-lpat31-once\nnext_entry=\n') "$out/rollback/first.env"
cp "$arch/SHA256SUMS" "$out/arch-recipe.sha256"
echo 'TG2_ARCH_VM_QUALIFIED=1' | tee "$out/result.txt"
