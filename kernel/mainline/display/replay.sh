#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only unchanged PR build inputs qualify. Manual builds never reuse a ZIP.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export LC_ALL=C
[[ $# == 1 && $1 == --check ]] || [[ $# == 0 ]] || exit 2
inputs=$(sha256sum SHA256SUMS arch/SHA256SUMS build.sh \
    display/{build.sh,harness.py,qualification.sha256,recipe.py,stock.sha256,chv-init.patch} \
    binder/{recipe.py,ml2.config} | sha256sum | cut -d' ' -f1)
if [[ $inputs != c9b9f9e200890c77fc183c984f51fb706b48c0434aff612ce0d4806c19ac74cd ]] ||
   ! sha256sum --strict --quiet -c SHA256SUMS display/qualification.sha256 ||
   ! (cd arch && sha256sum --strict --quiet -c SHA256SUMS) ||
   ! diff -u <(awk '$2 ~ /^patches\// {print $2}' SHA256SUMS) <(printf '%s\n' patches/*.patch); then
    echo 'MAP1 inputs changed; require a fresh build'
    if (( $# )); then exit 1; fi
    exit 0
fi
if (( $# )); then echo 'MAP1 recipe unchanged'; exit 0; fi
[[ $GITHUB_EVENT_NAME == pull_request && $GITHUB_REPOSITORY == E7G/xiaomi-latte-flash_tools ]] || exit 0
zip="$RUNNER_TEMP/map1-reference.zip"
url=https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-map1-display-lab-20261230/mipad2-7.4-map1-display-lab.zip
digest=910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9
if ! curl -fLsS --retry 2 --max-time 180 --max-filesize 51035699 -o "$zip" "$url"; then
    echo 'Reference unavailable; require a fresh build'
    exit 0
fi
printf '%s  %s\n' "$digest" "$zip" | sha256sum --strict -c -
chmod 644 "$zip"
# kmod must understand extended modversions. Use the same Arch snapshot,
# not the older kmod in the Ubuntu runner.
image=$(sed -n 's/^image=//p' binder/container.sh)
snapshot=$(sed -n 's/^snapshot=//p' binder/container.sh)
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$PWD,dst=/mainline,readonly" \
    --mount "type=bind,src=$zip,dst=/original.zip,readonly" \
    -e "DIGEST=$digest" -e "SNAPSHOT=$snapshot" "$image" bash -euo pipefail -c '
        printf "Server = https://archive.archlinux.org/repos/%s/\$repo/os/\$arch\n" "$SNAPSHOT" > /etc/pacman.d/mirrorlist
        pacman-key --init
        pacman-key --populate archlinux
        # Retry only transient archive transfer failures, before installation.
        deps=(--noconfirm --needed python kmod openssl zstd)
        for attempt in 1 2 3; do
            if LC_ALL=C pacman -Syuw "${deps[@]}" 2>&1 | tee /tmp/download.log; then break; fi
            if (( attempt == 3 )) ||
               grep -Eiq "invalid or corrupted|invalid signature|unknown trust|marginal trust|failed to validate" /tmp/download.log ||
               ! grep -Eiq "failed retrieving file.*(Operation too slow|timed out|reset by peer|HTTP error 5[0-9]{2}|returned error: 5[0-9]{2})" /tmp/download.log; then
                exit 1
            fi
            sleep "$((5 * attempt))"
        done
        pacman -Su "${deps[@]}"
        useradd -m builder
        cd /mainline
        runuser -u builder -- python3 -IB display/verify.py /original.zip --sha256 "$DIGEST" --negative
        runuser -u builder -- bash display/test-tablet-kit.sh /original.zip
    '
echo 'MAP1 replay: verified release, negative controls and kit; no new kernel or VM boot'
echo 'reused=true' >> "$GITHUB_OUTPUT"
