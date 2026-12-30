#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Exercise the extracted archive, not the checkout. No root, network or module load.
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 3 ]]
here=$(dirname "$(realpath -e "$0")")
src=$(realpath -e -- "$1")
headers=$(realpath -e -- "$2")
out=$(realpath -m -- "$3")
[[ ! -e $3 && ! -L $3 ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
kit=mipad2-mainline-kit
python3 -IB "$here/kit.py" first
(umask 022; TZ=UTC PYTHONHASHSEED=42 python3 -B "$here/kit.py" second)
diff -r first second
(cd first; sha256sum -c "$kit.tar.gz.sha256")
if python3 -IB "$here/kit.py" first >/dev/null 2>&1; then exit 1; fi
tar -xzf "first/$kit.tar.gz"
base=$PWD/$kit/kernel/mainline
app=$PWD/$kit/mipad2
(cd "$kit"
    sha256sum --strict --quiet -c SHA256SUMS
    [[ $(wc -l < SHA256SUMS) == 43 && $(find . -type f | wc -l) == 44 ]]
    [[ ! $(find . ! -type f ! -type d -print -quit) ]]
    [[ $(find . -type f -perm /111) == ./mipad2 ]]
    python3 -IB - <<'PY'
from pathlib import Path
import re
for doc in Path(".").rglob("*.md"):
    for link in re.findall(r"\]\(([^)]+)\)", doc.read_text()):
        if not link.startswith("https://"):
            path = (doc.parent / link).resolve()
            if not path.is_relative_to(Path.cwd()) or not path.is_file():
                raise SystemExit(f"broken local link: {doc}: {link}")
PY
)
"$app" --help
reject() {
    local rc=0
    "$app" "$@" >refused 2>&1 || rc=$?
    [[ $rc == 2 ]]
}
reject config
reject config missing
reject config "$headers/.config" wrong
rc=0
"$app" config "$headers/.config" > config-report || rc=$?
[[ $rc == 1 ]]
grep -F '启动路径缺项：' config-report | grep -F 'CONFIG_MMC_SDHCI_ACPI'
# Also cover the Arch VM's shortened mount, before starting the expensive guests.
mkdir -p mainline/quick
cp "$here"/{mipad2,config.py} mainline/quick/
rc=0
bash mainline/quick/mipad2 config "$headers/.config" > source-report || rc=$?
[[ $rc == 1 ]]
cmp config-report source-report
reject install
reject radio radio-review
reject radio radio-review --down
reject radio radio-review --local missing
reject radio radio-review --local missing --download
[[ ! -e radio-review ]]
reject check --force
reject build
reject patch "$src" review
reject patch "$src" review unknown
[[ ! -e review ]]
# On CI (a non-tablet), both default and explicit commands must refuse the host.
if [[ $(cat /sys/class/dmi/id/product_name 2>/dev/null || :) != Mipad2 ]]; then
    if "$app" >default 2>&1; then exit 1; fi
    if "$app" check >explicit 2>&1; then exit 1; fi
    cmp default explicit
    grep -F '未确认是小米平板 2' default
    "$app" build unused
    [[ ! -e unused ]]
fi
"$app" patch "$src" review frames exact discharge anf1 bluetooth
echo "623b3ada2ff9805a7e387b25c2fa07996d45ea19eb451b6419f2515fc4531ff6  review/mipad2.patch" | sha256sum -c -
for m in touch backlight; do
    bash "$base/$m/build.sh" "$PWD/$m" "$headers"
done
cp "$here"/test-{check.py,config.py,radio.py,compose.sh,build.sh} "$base/quick/"
python3 -IB "$base/quick/test-check.py"
python3 -IB "$base/quick/test-config.py"
python3 -IB "$base/quick/test-radio.py"
bash "$base/quick/test-build.sh"
bash "$base/quick/test-compose.sh" "$src"
(cd "$kit"; sha256sum --strict --quiet -c SHA256SUMS)
mkdir -- "$out"
cp first/"$kit".tar.gz{,.sha256} "$out/"
echo 'PASS: extracted kit, reproducibility, CLI, headers, offline checks and all profiles'
