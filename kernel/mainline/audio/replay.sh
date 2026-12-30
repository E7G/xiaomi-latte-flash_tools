#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Only skip compilation on an unchanged PR. Always repeat signed VM tests.
set -euo pipefail
export LC_ALL=C
umask 077
cd -- "$(dirname -- "$0")/.."
[[ $# == 0 || ( $# == 1 && $1 == --check ) ]] || exit 2
inputs=$(sha256sum audio/{build.sh,recipe.py,container.sh,scoped.patch,regress.py,vm/{codec.asl,signed.sh,signed-init.sh}} \
    binder/{ipc.c,check-versions.py} support.py patched.sha256 | sha256sum | cut -d' ' -f1)
if [[ $inputs != cbd7e91370ae97ac211012243c7ae7c2044078adb5f117e778ec60826c2c4c74 ]]; then
    echo 'Changed AUD1 inputs: require fresh build'
    [[ $# == 0 ]] || exit 1
    exit 0
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -IB audio/recipe.py "$work/recipe"
if (( $# )); then echo 'AUD1 recipe and VM inputs unchanged'; exit 0; fi
[[ $GITHUB_EVENT_NAME == pull_request && $GITHUB_REPOSITORY == E7G/xiaomi-latte-flash_tools ]] || exit 0
repo=repos/E7G/xiaomi-latte-flash_tools/actions
run=52716072662
sha=5fd94113f221495b20fac53ededab5f2a4f72e6f
id=18228755878
digest=f3d725d16dafdfa9c1e958e0b8b2b98371bd7eca7205c10e93a50dbf3dc50287
if ! gh api "$repo/artifacts/$id" > "$work/info.json"; then
    echo 'AUD1 archive unavailable; build instead'
    exit 0
fi
gh api "$repo/runs/$run" > "$work/run.json"
python3 -IB - "$work" "$sha" "$digest" "$run" "$id" <<'PYTHON'
import json
from pathlib import Path
import sys

_, folder, sha, digest, run, artifact = sys.argv
info, job = [json.loads((Path(folder) / name).read_bytes()) for name in ("info.json", "run.json")]
if (info["name"] != "mipad2-7.4-aud1-lab" or info["id"] != int(artifact)
        or info["digest"] != "sha256:" + digest or info["workflow_run"]["id"] != int(run)
        or info["workflow_run"]["head_sha"] != sha or job["id"] != int(run)
        or job["workflow_id"] != 474109117 or job["run_attempt"] != 1
        or job["head_repository"]["full_name"] != "E7G/xiaomi-latte-flash_tools"
        or job["event"] != "pull_request" or job["head_sha"] != sha
        or job["status"] != "completed" or job["conclusion"] != "success"):
    sys.exit("AUD1 provenance mismatch")
if info["expired"] is False:
    (Path(folder) / "available").touch()
PYTHON
[[ -f $work/available ]] || exit 0
gh api "$repo/artifacts/$id/zip" > "$work/aud1.zip"
echo "$digest  $work/aud1.zip" | sha256sum --strict -c -
mkdir "$work/input"
unzip -q "$work/aud1.zip" 'artifacts/*' Module.symvers results/versions.sha256 -d "$work/input"
cmp "$work/recipe/SHA256SUMS" "$work/input/artifacts/recipe.sha256"
cmp "$work/recipe/patched.sha256" "$work/input/artifacts/patched.sha256"
(cd "$work/input/artifacts"; sha256sum --quiet --strict -c SHA256SUMS)
(cd "$work/input"; sha256sum -c results/versions.sha256)
chmod -R a+rX "$work/input"
[[ ! -e $RUNNER_TEMP/aud1-original ]]
mv -T "$work/input" "$RUNNER_TEMP/aud1-original"
echo 'reused=true' >> "$GITHUB_OUTPUT"
