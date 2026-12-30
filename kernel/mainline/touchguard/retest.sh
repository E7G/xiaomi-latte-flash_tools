#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only called by replay-vm.sh in the disposable container.
set -euo pipefail
[[ $EUID != 0 && $PWD == /home/builder && -d /result ]]
here=/repo/kernel/mainline
if [[ $MODE == reused ]]; then
    cp -r "$here" mainline
    cd mainline
    # The parent guest and current builder are hash-checked by replay.sh.
    for file in signed.sh signed-init.sh; do
        sed 's/aud1/tg2/g;s/AUD1/TG2/g' "audio/vm/$file" > "touchguard/vm/$file"
    done
    cp audio/vm/codec.asl touchguard/vm/
    bash touchguard/vm/signed.sh /original/artifacts /result/signed /original/Module.symvers
    diff -u <(printf 'TG2_PASS=tablet\nTG2_PASS=model\n') /result/signed/result.txt
    cd ..
fi
bash "$here/navkeys/test-tg2.sh" /original/artifacts /result/keys
bash "$here/touchguard/qualify-arch.sh" /original /lpat31.tar.zst /result/arch
# Bundle only the public, matched kernel files and symbol table, never the signing tree.
cp -r /original/artifacts /original/Module.symvers /result/
(cd /result; sha256sum Module.symvers > versions.sha256)
