#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$1"
echo 'cd98b4db18991cc4765b2cb32c9490f02892e53091edc857a4fe2600223f299c  first.grubenv' | sha256sum -c -
if grep -E '\[FAILED\]|Failed with result|Kernel panic|BUG:|Oops:' first.clean.log; then exit 22; fi
line=0
marks=(
    QUAL_ONE_SHOT_CONSUMED=1 'ML1: early ACM unavailable' 'Switching root.'
    'Started Bounded Mi Pad' 'Reached target Multi-User System'
    ML1_REAL_ROOT_MODULE={veth,brcmutil,cfg80211,brcmfmac}
    ML1_LOCK_REFUSED ML1_BAD_ARGS_REFUSED ML1_SYSTEMD_ROOT_PASS ML1_REQUEST_STABLE_RETURN
    "mipad2-ml1-return.service: Deactivated successfully."
    "reboot: Restarting system" QUAL_LPAT31_PASS=1
)
for mark in "${marks[@]}"; do
    n=$(grep -nF "$mark" first.clean.log | cut -d: -f1)
    [[ $n =~ ^[0-9]+$ && $n -gt $line ]]
    line=$n
    echo "$n $mark"
done
echo 'PASS: ML1 systemd real root, signed modules, timed reboot to LPAT31, default unchanged' | tee result.txt
