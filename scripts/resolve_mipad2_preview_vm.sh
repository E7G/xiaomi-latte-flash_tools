#!/usr/bin/env bash
# Authenticate the Actions producer before downloading an exact VM input.
set -euo pipefail

kind=$1
case "$kind" in package|usb) ;; *) exit 2 ;; esac
pins=$(python3 -B scripts/select_mipad2_preview_vm.py "$kind" \
    --profile="$INPUT_PROFILE" --run="$INPUT_RUN_ID" \
    --producer-sha="$INPUT_PRODUCER_SHA" --sha256="$INPUT_ARTIFACT_SHA")
declare -A fields
while IFS='=' read -r name value; do fields[$name]=$value; done <<< "$pins"
api_url="repos/$GITHUB_REPOSITORY/actions/runs/${fields[run]}"
gh api "$api_url" | jq -e --arg sha "${fields[producer_sha]}" --arg kind "$kind" \
    --arg profile "${fields[profile]}" --arg retained "${fields[retained]}" '
    .head_sha == $sha and .event == "workflow_dispatch" and
    .path == ".github/workflows/build-dnx.yml" and
    (($profile == "r32" and $retained == "true") or
      .display_title == ("Mi Pad 2 7.2.15 " + $profile + " USB and DNX preview")) and
    ($kind == "package" or (.status == "completed" and .conclusion == "success"))'
if [[ "$kind" == package ]]; then
    gh api "$api_url/jobs" |
        jq -e '[.jobs[] | select(.name == "kernel" and .status == "completed" and .conclusion == "success") |
          .steps[] | select(.name == "Upload kernel package for DNX job" and .conclusion == "success")] |
          length == 1'
else
    gh api "$api_url/jobs" |
        jq -e '[.jobs[] | select(.name == "dnx" and .status == "completed" and .conclusion == "success") |
          .steps[] | select(.name == "Upload one-click USB installer image" and .conclusion == "success")] |
          length == 1'
fi
printf '%s\n' "$pins" >> "$GITHUB_OUTPUT"
