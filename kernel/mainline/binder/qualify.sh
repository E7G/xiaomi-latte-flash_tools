#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Run on a clean Arch builder with a trusted build, not on the tablet.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ $EUID != 0 && $# == 4 ]] || { echo 'Need PACKAGE SYMVERS LPAT31 NEW_RESULTS as an ordinary user.' >&2; exit 2; }
pkg=$(realpath -e "$1")
art=$pkg/artifacts
lp=$(realpath -e "$3")
mkdir -- "$4"
out=$(realpath -e "$4")
temp=$(mktemp -d -t latte-arch.XXXXXXXX)
trap 'rm -rf -- "$temp"' EXIT
python3 -I -B "$here/arch-lab.py" "$temp/ml2"
arch=$temp/ml2/arch
cmp "$temp/ml2/SHA256SUMS" "$art/recipe.sha256"
python3 -I -B "$here/check-versions.py" "$2" "$pkg" | tee "$out/versions.txt"
bash "$here/test-vm.sh" ml2 "$art" "$out/ipc"
bash "$arch/prepare.sh" "$art" "$out/slot"
bash "$arch/test-boot.sh" "$out/slot" "$out/no-udc" no-udc </dev/null
bash "$arch/test-rollback.sh" "$out/slot" "$lp" "$out/rollback" </dev/null
(cd "$out/slot"
 sha256sum -c SHA256SUMS
 sha256sum -c ../no-udc/tested.sha256
 sha256sum -c ../rollback/tested.sha256)
(cd "$art"; sha256sum -c "$out/slot/inputs.sha256"; sha256sum -c "$out/ipc/pair.sha256")
cmp "$out/slot/vmlinuz" "$art/vmlinuz-7.4.0-mipad2-ml2"
cmp "$out/rollback/first.env" "$out/rollback/second.env"
echo 'ML2_ARCH_VM_QUALIFIED=1'
