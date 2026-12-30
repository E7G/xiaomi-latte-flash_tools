#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Verification-only PRs can test the exact qualified ZIP. A manual dispatch
# always rebuilds, as does a change to the kernel, probe, SDK or VM inputs.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export LC_ALL=C
[[ $# == 1 && $1 == --check ]] || [[ $# == 0 ]] || exit 2
inputs=$(sha256sum SHA256SUMS build.sh arch/SHA256SUMS \
    binder/{arch-lab.py,build.sh,check-versions.py,container.sh,ipc.c,ml2.config,qualify.sh,recipe.py,test-vm.sh} \
    | sha256sum | cut -d' ' -f1)
if [[ $inputs != ba3898cd779bd283c02f04af276325110e69e4635ff90ff71ea4bfdf926f3367 ]] ||
   ! sha256sum --strict --quiet -c SHA256SUMS ||
   ! (cd arch && sha256sum --strict --quiet -c SHA256SUMS) ||
   ! diff -u <(awk '$2 ~ /^patches\// {print $2}' SHA256SUMS) <(printf '%s\n' patches/*.patch); then
    echo 'ML2 inputs changed; require a fresh build'
    if (( $# )); then exit 1; fi
    exit 0
fi
if (( $# )); then echo 'ML2 recipe unchanged'; exit 0; fi
[[ $GITHUB_EVENT_NAME == pull_request && $GITHUB_REPOSITORY == E7G/xiaomi-latte-flash_tools ]] || exit 0
zip="$RUNNER_TEMP/ml2-reference.zip"
url=https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml2-binder-lab-20261230/mipad2-7.4-ml2-binder-lab.zip
if ! curl -fLsS --retry 2 --max-time 180 -o "$zip" "$url"; then
    echo 'Reference unavailable; require a fresh build'
    exit 0
fi
chmod 644 "$zip"
# kmod must understand extended modversions. Use the same Arch snapshot,
# not the older kmod in the Ubuntu runner.
image=$(sed -n 's/^image=//p' binder/container.sh)
snapshot=$(sed -n 's/^snapshot=//p' binder/container.sh)
docker run --rm --security-opt=no-new-privileges \
    --mount "type=bind,src=$PWD,dst=/mainline,readonly" \
    --mount "type=bind,src=$zip,dst=/original.zip,readonly" \
    -e "SNAPSHOT=$snapshot" "$image" bash -euo pipefail -c '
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
        sha256sum --strict --quiet -c binder/systemd.sha256
        runuser -u builder -- python3 -I -B binder/test-verify.py /original.zip
        runuser -u builder -- bash binder/test-tablet-kit.sh /original.zip
    '
echo 'ML2 replay: original ZIP and negative controls, no new kernel or guest boot'
echo 'reused=true' >> "$GITHUB_OUTPUT"
