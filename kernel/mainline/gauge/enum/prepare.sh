#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Review one change only; never modify the supplied tree or the installed system.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID != 0 && $# == 2 ]] || { echo "Usage: bash prepare.sh LINUX_74 NEW_OUTPUT (ordinary user)" >&2;exit 2; }
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
here=$(dirname "$(realpath -e "$0")")
src=$(realpath -e "$1")
file=drivers/acpi/x86/utils.c
board=drivers/platform/x86/x86-android-tablets
before=0330ce0ad99094ca431c42f9410850a9fbc111f075f4c470e201dd8458a03bcd
after=12cad25318762fc8ff573357c4ae5d832527039575bf4f3d42b8aa699cacce78
# In particular, NEVER suppress ANF1 with the integrated tablet driver:
# that version reuses the ACPI client rather than creating its own.
(cd "$src"; sha256sum --strict -c - <<SUMS
$before  $file
1e5c66d2ced9c3c3b067ae58d5eee55be20dd4a46ffd1d6f0e7eebad9460d3b5  $board/other.c
4b4168a26ddc7338db807cc102e8b4a4480fe5f73140c64108f4fc0bb57ba5af  $board/core.c
ab84d5d2fa795f432b29de99cb6b770b31bdb990a445e5d4b10dbaf08694a7fe  $board/dmi.c
SUMS
)
echo "0b23de02ea4eaf06a1c39e6bae610143386a9b42f03626214e9bd73464a57516  $here/anf1.patch" | sha256sum -c -
mkdir -- "$2"
cd "$2"
install -Dm644 "$src/$file" "$file"
echo "$before  $file" | sha256sum -c -
export GIT_CEILING_DIRECTORIES="$(dirname "$(pwd -P)")"
git apply "$here/anf1.patch"
echo "$after  $file" | sha256sum -c -
echo "$after  $file" > SHA256SUMS
echo "Staged $file only; requires the stock Mi Pad 2 board driver and PWM support."
