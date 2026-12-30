#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Stage one reversible patch against upstream 7.4; never edit the user's tree.
set -euo pipefail
export LC_ALL=C
umask 077
usage() {
    echo "Usage (non-root): bash $0 LINUX_74 NEW_DIR [bluetooth] [anf1] [discharge] [exact] [frames]" >&2
    exit 2
}
[[ $EUID != 0 && $# -ge 3 && $# -le 7 ]] || usage
base=$(dirname "$(dirname "$(realpath -e "$0")")")
src=$(realpath -e -- "$1")
dst=$(realpath -m -- "$2")
[[ -d $src && -d $(dirname "$dst") && ! -e $2 && ! -L $2 ]] || usage
[[ ! -e $dst && ! -L $dst && ! -L ${2%/} ]] || usage
[[ $2 != */ && $2 != */. && $2 != */.. ]] || usage
case "$dst/" in "$src/"*|"$base/"*) usage ;; esac
case "$dst" in *$'\n'*|*\\*) usage ;; esac
shift 2
bt=0; ac=0; dg=0; exact=0; frames=0
for item in "$@"; do
    case "$item" in
        bluetooth) [[ $bt == 0 ]] || usage; bt=1 ;;
        anf1) [[ $ac == 0 ]] || usage; ac=1 ;;
        discharge) [[ $dg == 0 ]] || usage; dg=1 ;;
        frames) [[ $frames == 0 ]] || usage; frames=1 ;;
        exact) [[ $exact == 0 ]] || usage; exact=1 ;;
        *) usage ;;
    esac
done
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
# Refuse a modified tablet driver even for a partial profile. No profile
# here is intended to be stacked on a downstream kernel.
(cd "$src"; sha256sum --strict -c - <<'BOARD'
1e5c66d2ced9c3c3b067ae58d5eee55be20dd4a46ffd1d6f0e7eebad9460d3b5  drivers/platform/x86/x86-android-tablets/other.c
BOARD
)
echo "006f3bc6f68b3388146e9cf00acdd15d2a37cd6ab1537b786d86fb37c15c0b27  $src/Makefile" | sha256sum -c -
# Avoid a TMPDIR inside the source tree.
case "$(realpath -e -- "${TMPDIR:-/tmp}")/" in "$src/"*) usage ;; esac
work=$(mktemp -d)
work=$(realpath -e -- "$work")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
u=drivers/acpi/x86/utils.c
b=drivers/power/supply/bq27xxx_battery.c
files=()
mkdir orig result
export GIT_CEILING_DIRECTORIES="$work"
if (( ac || bt )); then
    files+=("$u")
    install -Dm644 "$src/$u" "orig/$u"
    echo "0330ce0ad99094ca431c42f9410850a9fbc111f075f4c470e201dd8458a03bcd  orig/$u" | sha256sum -c -
    if (( ac )); then
        bash "$base/gauge/enum/prepare.sh" "$src" enum
        install -Dm644 "enum/$u" "result/$u"
        digest=12cad25318762fc8ff573357c4ae5d832527039575bf4f3d42b8aa699cacce78
    else
        install -Dm644 "orig/$u" "result/$u"
    fi
    if (( bt )); then
        patch=$base/bluetooth/bcm2e9c.patch
        echo "897cad95dee60c3829f72db24dce2d05d072685ad8a16cf00535c7f26b9d826e  $patch" | sha256sum -c -
        (cd result; git apply "$patch")
        digest=3cdd995ce34e163d9e180eb022ba629b9a0574133aac3e0281466da816c024b6
        if (( ac )); then digest=7eb7bef0f8ec1125c21a73b9b26749da36521b941c5ab015de1779b93072c84e;fi
    fi
    echo "$digest  result/$u" | sha256sum -c -
fi
if (( dg )); then
    files+=("$b")
    install -Dm644 "$src/$b" "orig/$b"
    echo "7ac7584accdd9ded4780b4fc5dd136abac367d50f6b3df964f0e2273557b4ccc  orig/$b" | sha256sum -c -
    bash "$base/gauge/prepare.sh" "$src" status
    install -Dm644 "status/$b" "result/$b"
fi
if (( exact )); then
    # Lock every affected upstream file before changing the five original
    # vendor/product pairs. The optional Bluetooth entry is already exact.
    pins=$base/quick/exact.sha256
    echo "ae26395f6ac5362139ee72a288a92d106085b1eee5aac370fe8f6bcc541d8f7d  $pins" | sha256sum -c -
    (cd "$src"; sha256sum --strict -c "$pins")
    while read -r _ file; do
        if [[ ! -f "orig/$file" ]]; then
            files+=("$file")
            install -Dm644 "$src/$file" "orig/$file"
            install -Dm644 "orig/$file" "result/$file"
        fi
        [[ $(grep -Fc 'DMI_MATCH(DMI_SYS_VENDOR, "Xiaomi Inc"),' "result/$file") == 1 ]]
        [[ $(grep -Fc 'DMI_MATCH(DMI_PRODUCT_NAME, "Mipad2"),' "result/$file") == 1 ]]
        sed -i -e '/DMI_MATCH(DMI_SYS_VENDOR, "Xiaomi Inc")/s/DMI_MATCH/DMI_EXACT_MATCH/' \
               -e '/DMI_MATCH(DMI_PRODUCT_NAME, "Mipad2")/s/DMI_MATCH/DMI_EXACT_MATCH/' "result/$file"
    done < "$pins"
fi
if (( frames )); then
    h=drivers/hid/i2c-hid/i2c-hid-core.c
    files+=("$h")
    install -Dm644 "$src/$h" "orig/$h"
    echo "c797152f5933d3d0943b6f156e88659505e6fba9c9f06712516a9a01397afe9d  orig/$h" | sha256sum -c -
    patch=$base/touch/frames/ftsc-size.patch
    echo "d7dfa27d8088c8084c1d3933c43b19a2fc6ff4344d1ad534b42dabd7eaa8c938  $patch" | sha256sum -c -
    install -Dm644 "orig/$h" "result/$h"
    (cd result; git apply "$patch")
    echo "f12bef0aec520991aeff4ea25f8547392da3d64515de0c683ba7b2915865eac5  result/$h" | sha256sum -c -
fi
for file in "${files[@]}"; do
    cmp "$src/$file" "orig/$file"
    printf 'diff --git a/%s b/%s\n' "$file" "$file"
    diff -u --label "a/$file" --label "b/$file" "orig/$file" "result/$file" || [[ $? == 1 ]]
done > mipad2.patch
cp -R orig replay
(cd replay; git apply --check ../mipad2.patch; git apply ../mipad2.patch)
diff -r result replay
(cd replay; git apply -R ../mipad2.patch)
diff -r orig replay
(cd orig; sha256sum "${files[@]}") > before.sha256
(cd result; sha256sum "${files[@]}") > after.sha256
sha256sum before.sha256 after.sha256 mipad2.patch > SHA256SUMS
mkdir -- "$dst"
cp -- before.sha256 after.sha256 mipad2.patch SHA256SUMS "$dst/"
echo "已生成并验证正反向补丁：$dst/mipad2.patch；未修改内核源码、安装或重启。"
