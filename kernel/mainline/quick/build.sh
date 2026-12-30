#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only build eligible optional modules, as an ordinary user. Never sudo or install.
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 ]] || { echo "Usage (non-root): bash $0 NEW_OUTPUT_DIR" >&2; exit 2; }
base=$(dirname "$(dirname "$(realpath -e "$0")")")
build=()
for item in touch backlight; do
    rc=0
    report=$(sh "$base/$item/check.sh" 2>&1) || rc=$?
    printf '%s [%s]: %s\n' "$item" "$rc" "$report"
    case "$rc:$report" in
        0:PRESENT:*|0:BOUND:*|1:SKIP:*) ;;
        2:CANDIDATE:*) build+=("$item") ;;
        *) echo "Unexpected $item check result; stopping" >&2; exit 1 ;;
    esac
done
if (( ! ${#build[@]} )); then
    echo '没有适用的外置模块，未创建目录。'
    exit 0
fi
# kbuild treats spaces in M= as multiple external modules.
target=$(realpath -m -- "$1")
[[ $target != *[[:space:]]* && $target != *:* ]] || { echo '请使用不含空格、冒号的输出路径。' >&2; exit 1; }
mkdir -- "$1"
out=$(realpath -e "$1")
for item in "${build[@]}"; do
    bash "$base/$item/build.sh" "$out/$item"
done
echo '仅编译，未加载。阅读对应 README 后，可按需逐项试用：'
for item in "${build[@]}"; do
    ko=latte-touch
    if [[ $item == backlight ]]; then ko=latte-bl; fi
    printf 'sudo sh %q %q\n' "$base/$item/try.sh" "$out/$item/$ko.ko"
done
