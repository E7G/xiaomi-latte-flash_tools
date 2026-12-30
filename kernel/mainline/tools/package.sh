#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
src=$(realpath -e "$1")
out=$(realpath -e "$2")
work=$(realpath -e "$3")
rel=7.4.0-mipad2-ml1
[[ $(cat "$out/include/config/kernel.release") == "$rel" ]]
(cd "$src"; sha256sum --quiet -c "$here/../patched.sha256")
stage=$(mktemp -d "$work/package.XXXXXXXX")
mkdir "$stage/artifacts"
art=$stage/artifacts
make -s -C "$src" O="$out" LLVM=1 LOCALVERSION= INSTALL_MOD_PATH="$stage" INSTALL_MOD_STRIP=1 modules_install
mods=$stage/lib/modules/$rel
if [[ -L "$mods/build" ]]; then unlink "$mods/build"; fi
depmod -b "$stage" "$rel"
cp "$out/arch/x86/boot/bzImage" "$art/vmlinuz-$rel"
cp "$out/.config" "$art/config-$rel"
cp "$out/System.map" "$art/System.map-$rel"
cp "$out/certs/signing_key.x509" "$art/module-cert.der"
python3 "$here/modules.py" "$mods" "$art/module-cert.der" "$rel" > "$art/modules.json"
tar -C "$stage" --zstd -cf "$art/modules-$rel.tar.zst" "lib/modules/$rel"
sh "$here/config.sh" "$out/.config" mainline-7.4 > "$art/config-audit.log"
cp "$work/host.log" "$art/"
cp "$here/../patched.sha256" "$art/"
cp "$here/../SHA256SUMS" "$art/recipe.sha256"
(cd "$art"; sha256sum -- * > SHA256SUMS)
echo "Artifacts (not installed): $art"
