#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
cd "$1"
echo 'cd98b4db18991cc4765b2cb32c9490f02892e53091edc857a4fe2600223f299c  first.grubenv' | sha256sum -c -
if grep -E '\[FAILED\]|Failed with result|Kernel panic|BUG:|Oops:' first.clean.log; then exit 22; fi
# Require every individual observation, even if the final marker survived
# a truncated console capture. Use the manifest from the verified ZIP.
[[ $(wc -l < ml1-modules) == 37 ]]
sed -n 's/^.*ML1_REAL_ROOT_MODULE=//p' first.clean.log | cmp ml1-modules -
awk '/^registered / {print "ML1_REGISTERED=" $2 "/" $3}
     /^request / {print "ML1_REQUEST=" $2; print "ML1_REGISTERED=" $4 "/" $5}' \
    "$here/board-drivers" > expected-drivers.txt
[[ $(grep -c '^ML1_REGISTERED=' expected-drivers.txt) == 26 ]]
[[ $(grep -c '^ML1_REQUEST=' expected-drivers.txt) == 11 ]]
sed -nE 's/^.*(ML1_(REGISTERED|REQUEST)=)/\1/p' first.clean.log | cmp expected-drivers.txt -
line=0
marks=(
    QUAL_ONE_SHOT_CONSUMED=1 'ML1: early ACM unavailable' 'Switching root.'
    'Started Bounded Mi Pad' 'Reached target Multi-User System'
    ML1_CAMERA_PRELOAD=atomisp_gmin_platform ML1_BOARD_DRIVERS_PASS ML1_ALL_37_LIVE
    ML1_LOCK_REFUSED ML1_BAD_ARGS_REFUSED ML1_SYSTEMD_ROOT_PASS ML1_CONSOLE_RETURN_VERIFIED
    "mipad2-ml1-console-return.service: Deactivated successfully."
    "reboot: Restarting system" QUAL_LPAT31_PASS=1
)
for mark in "${marks[@]}"; do
    n=$(grep -nF "$mark" first.clean.log | cut -d: -f1)
    [[ $n =~ ^[0-9]+$ && $n -gt $line ]]
    line=$n
    echo "$n $mark"
done
echo 'PASS: ML1 systemd real root, 26 driver registrations, 37 signed modules live, timed reboot to LPAT31, default unchanged' | tee result.txt
