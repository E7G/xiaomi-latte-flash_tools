#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# PR-only fast path for the already qualified ML1 recipe. A changed recipe
# or expired artifact falls back to a fresh kernel.org build.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
cd "$root"
[[ ${GITHUB_EVENT_NAME:-} == pull_request && ${GITHUB_REPOSITORY:-} == E7G/xiaomi-latte-flash_tools ]] || exit 0
[[ $(sha256sum build.sh | cut -d' ' -f1) == ecc78832cdba4c46ed5a7db3d30f7a852abfdbf735f3b3d3c090a610ab0d2b43 ]] || exit 0
[[ $(sha256sum SHA256SUMS | cut -d' ' -f1) == 49053c381d04b6c6721f148e49908f20c34222117c884ea5f67a1718e128be88 ]] || exit 0
sha256sum --quiet -c SHA256SUMS
# New patch files are not covered by an old manifest.
if ! diff -u <(awk '$2 ~ /^patches\// {print $2}' SHA256SUMS) <(printf '%s\n' patches/*.patch); then exit 0; fi
run=52635459178
artifact=18194421538
repo=repos/E7G/xiaomi-latte-flash_tools/actions
source=cf8f853e3303b5a4ab959bab168e918e1d1f7446
digest=8d1ef2a1be887c7c25b09fb0275569ab91d28e476480f46e77a1a4a376b32739
if ! gh api "$repo/artifacts/$artifact" > "$WORK/published.json"; then
    echo 'Pinned artifact unavailable; building from source'
    exit 0
fi
if jq -e '.expired == true' "$WORK/published.json" >/dev/null; then exit 0; fi
jq -e --arg src "$source" --arg digest "sha256:$digest" --argjson run "$run" '
    .expired == false and .digest == $digest and .workflow_run.id == $run and
    .workflow_run.head_sha == $src and .name == "mipad2-7.4-ml1-lab"
' "$WORK/published.json"
gh api "$repo/runs/$run" | jq -e --arg src "$source" '
    .conclusion == "success" and .status == "completed" and .run_attempt == 1 and
    .head_repository.full_name == "E7G/xiaomi-latte-flash_tools" and
    .workflow_id == 473643021 and .event == "pull_request" and .head_sha == $src
'
gh api "$repo/artifacts/$artifact/zip" > "$WORK/source.zip"
echo "$digest  $WORK/source.zip" | sha256sum -c -
unzip -q "$WORK/source.zip" -d "$WORK/download"
art=("$WORK"/download/package.*/artifacts)
[[ ${#art[@]} == 1 ]]
(cd "$art"; sha256sum --quiet -c SHA256SUMS; sha256sum -c "$WORK/download/efi/tested.sha256")
cmp SHA256SUMS "$art/recipe.sha256"
mkdir "$WORK/package.replay"
mv -T "$art" "$WORK/package.replay/artifacts"
echo "Replaying exact kernel and modules from $run; boot evidence will be regenerated."
echo 'reused=true' >> "$GITHUB_OUTPUT"
