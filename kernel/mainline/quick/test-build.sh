#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Test selection without using the host kernel, host sysfs, sudo or Kbuild.
set -euo pipefail
[[ $EUID != 0 ]]
here=$(dirname "$(realpath -e "$0")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir quick touch backlight
cp "$here/build.sh" quick/
for m in touch backlight; do
    cat > "$m/build.sh" <<'SCRIPT'
set -eu
mkdir -- "$1"
echo "$1" >> builds
SCRIPT
done
check() {
    printf 'echo "%s: fixture"\nexit %d\n' "$2" "$3" > "$1/check.sh"
}
check touch PRESENT 0
check backlight SKIP 1
bash quick/build.sh none
[[ ! -e none && ! -e builds ]]
check touch CANDIDATE 2
bash quick/build.sh screen > one
[[ -d screen/touch && ! -e screen/backlight ]]
grep -Fq '/touch/latte-touch.ko' one
check backlight CANDIDATE 2
bash quick/build.sh both > two
[[ -d both/touch && -d both/backlight ]]
[[ $(grep -c '^sudo sh ' two) == 2 ]]
grep -Fq '/backlight/latte-bl.ko' two
check touch SKIP 1
bash quick/build.sh panel
[[ ! -e panel/touch && -d panel/backlight ]]
for invalid in panel 'with spaces' 'bad:path'; do
    if bash quick/build.sh "$invalid"; then exit 1; fi
done
[[ ! -e 'with spaces' && ! -e 'bad:path' ]]
check touch CANDIDATE 2
check backlight ERROR 2
if bash quick/build.sh failed; then exit 1; fi
[[ ! -e failed && $(wc -l < builds) == 4 ]]
check backlight CANDIDATE 2
echo 'exit 42' > backlight/build.sh
if bash quick/build.sh partial > output; then exit 1; fi
if grep -q 'sudo' output; then exit 1; fi
echo 'Module selection, refusal and failure cases passed'
