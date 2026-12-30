#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only skip compilation on an unchanged PR. Always repeat signed VM tests.
set -euo pipefail
export LC_ALL=C
umask 077
cd -- "$(dirname -- "$0")/.."
[[ $# == 0 || ( $# == 1 && $1 == --check ) ]] || exit 2
inputs=$(sha256sum touchguard/{build.sh,local.sh,recipe.py,08-shared-touch.patch,test.patch} \
    audio/{build.sh,recipe.py,container.sh,scoped.patch,regress.py,vm/{codec.asl,signed.sh,signed-init.sh}} \
    binder/{ipc.c,check-versions.py} support.py patched.sha256 | sha256sum | cut -d' ' -f1)
if [[ $inputs != 55995d880baaa5c3700f2ee373209cfce8b17f83a1228d3e4177d419d3b8bbe6 ]]; then
    echo 'Changed TG2 inputs: require fresh build'
    [[ $# == 0 ]] || exit 1
    exit 0
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -IB touchguard/recipe.py "$work/recipe"
if (( $# )); then echo 'TG2 recipe and VM inputs unchanged'; exit 0; fi
[[ $GITHUB_EVENT_NAME == pull_request && $GITHUB_REPOSITORY == E7G/xiaomi-latte-flash_tools ]] || exit 0
repo=repos/E7G/xiaomi-latte-flash_tools/actions
run=52737120210
sha=5e90c049538099bd035e0b863268f25c19700436
id=18235723275
digest=8bf9d0495046aeccf480e46d14a680773b00200b098558267106feaad840b3c0
if ! gh api "$repo/artifacts/$id" > "$work/info.json"; then
    echo 'TG2 archive unavailable; build instead'
    exit 0
fi
gh api "$repo/runs/$run" > "$work/run.json"
python3 -IB - "$work" "$sha" "$digest" "$run" "$id" <<'PYTHON'
import json
from pathlib import Path
import sys

_, folder, sha, digest, run, artifact = sys.argv
info, job = [json.loads((Path(folder) / name).read_bytes()) for name in ("info.json", "run.json")]
if (info["name"] != "mipad2-7.4-tg2-lab" or info["id"] != int(artifact)
        or info["digest"] != "sha256:" + digest or info["workflow_run"]["id"] != int(run)
        or info["workflow_run"]["head_sha"] != sha or job["id"] != int(run)
        or job["workflow_id"] != 474240733 or job["run_attempt"] != 1
        or job["head_repository"]["full_name"] != "E7G/xiaomi-latte-flash_tools"
        or job["event"] != "pull_request" or job["head_sha"] != sha
        or job["status"] != "completed" or job["conclusion"] != "success"):
    sys.exit("TG2 provenance mismatch")
if info["expired"] is False:
    (Path(folder) / "available").touch()
PYTHON
[[ -f $work/available ]] || exit 0
gh api "$repo/artifacts/$id/zip" > "$work/tg2.zip"
echo "$digest  $work/tg2.zip" | sha256sum --strict -c -
mkdir "$work/input"
unzip -q "$work/tg2.zip" 'artifacts/*' Module.symvers results/versions.sha256 -d "$work/input"
cmp "$work/recipe/SHA256SUMS" "$work/input/artifacts/recipe.sha256"
cmp "$work/recipe/patched.sha256" "$work/input/artifacts/patched.sha256"
(cd "$work/input/artifacts"; sha256sum --quiet --strict -c SHA256SUMS)
(cd "$work/input"; sha256sum -c results/versions.sha256)
chmod -R a+rX "$work/input"
[[ ! -e $RUNNER_TEMP/tg2-original && ! -L $RUNNER_TEMP/tg2-original ]]
mv -T "$work/input" "$RUNNER_TEMP/tg2-original"
echo 'reused=true' >> "$GITHUB_OUTPUT"
