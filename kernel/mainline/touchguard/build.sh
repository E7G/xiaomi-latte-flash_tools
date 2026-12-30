#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Reuse the frozen AUD1 tooling in a private copy, never rewrite its inputs.
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && $(uname -m) == x86_64 ]] || {
    echo "Usage: bash touchguard/build.sh container|local|check NEW_OUTPUT" >&2
    exit 2
}
case "$1" in container|local|check) ;; *) exit 2 ;; esac
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
out=$(realpath -m "$2")
[[ ! -e $2 && ! -L $2 && -d $(dirname "$out") && $out != *[[:space:]]* ]]
[[ $out != "$root" && $out != "$root/"* ]]
if [[ -n ${TARBALL:-} ]]; then TARBALL=$(realpath -e "$TARBALL"); fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp -r "$root" "$tmp/mainline"
cd "$tmp/mainline"
# The container uses its own unprivileged builder UID; $tmp stays private.
if [[ $1 == container ]]; then chmod -R a+rX .; fi
sha256sum -c <<'PINS'
ca807e17d3ec87a5d56936c4d73413173407d9fd3f75e74321ef21952e238ca2  audio/vm/signed-init.sh
6ee5fafbffe5c221e95e40e28abcd5fbc2870f8a882923ff34d982542c252415  audio/vm/signed.sh
2bbd3fe2d97b9615be8c125867dcf5237dc0110cbde41aa510a67d4dd9cfe2eb  audio/vm/codec.asl
df0b5a41b4a72d9654a49a6ef47d33c88fc156ecda941659721a1c17063d09f1  audio/container.sh
PINS
for file in signed.sh signed-init.sh; do
    sed 's/aud1/tg2/g;s/AUD1/TG2/g' "audio/vm/$file" > "touchguard/vm/$file"
    bash -n "touchguard/vm/$file"
done
cp audio/vm/codec.asl touchguard/vm/
sed 's|/mainline/audio/build.sh|/mainline/touchguard/local.sh|;s/aud1/tg2/g' audio/container.sh > touchguard/container.sh
bash -n touchguard/container.sh
case "$1" in
    container)
        chmod a+r touchguard/vm/{signed.sh,signed-init.sh,codec.asl}
        bash touchguard/container.sh "$out" ;;
    local) bash touchguard/local.sh "$out" ;;
    check) python3 -IB touchguard/recipe.py "$out"
           (cd "$out"; sha256sum --quiet -c SHA256SUMS) ;;
esac
