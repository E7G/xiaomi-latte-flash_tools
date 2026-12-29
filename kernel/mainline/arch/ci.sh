#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Run inside a disposable Arch builder, with the repository and inputs read-only.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
art=$(realpath -e "${1:?artifact directory}")
fallback=$(realpath -e "${2:?LPAT31 archive}")
out=$(realpath -e "${3:?empty output directory}")
test -z "$(ls -A "$out")"
(cd "$here"; sha256sum --quiet -c SHA256SUMS)
python3 -B "$here/test-pair.py" "$art"
bash "$here/prepare.sh" "$art" "$out/slot"
if bash "$here/prepare.sh" "$art" "$out/slot"; then
    echo 'Existing slot accepted' >&2
    exit 1
fi
bash "$here/test-boot.sh" "$out/slot" "$out/no-udc" no-udc
bash "$here/test-rollback.sh" "$out/slot" "$fallback" "$out/rollback"
(cd "$out/slot"
 sha256sum -c SHA256SUMS
 sha256sum -c ../no-udc/tested.sha256
 sha256sum -c ../rollback/tested.sha256)
(cd "$art"; sha256sum -c "$out/slot/inputs.sha256")
echo 'ML1_ARCH_VM_QUALIFIED=1'
