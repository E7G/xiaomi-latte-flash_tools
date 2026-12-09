#!/usr/bin/env bash
# Replay the exact R92 ALPM without mounting, contacting or changing a tablet.
set -Eeuo pipefail
umask 077
export LC_ALL=C
usage() {
    printf '%s\n' 'Usage: bash replay.sh MANIFEST PACKAGE_SHA256 LPAT31_DIR ARCH_PKG_CACHE ARCH_EXTRA_PKG_CACHE NEW_OUTPUT_DIR'
}
if [[ $# = 1 && $1 == --help ]]; then usage; exit; fi
if [[ $# != 6 || ! $2 =~ ^[a-f0-9]{64}$ ]]; then usage >&2; exit 2; fi
scripts=$(cd -- "$(dirname -- "$0")" && pwd -P)
m=$(realpath -e -- "$1")
p=$2
export R92_LPAT31_INPUT
R92_LPAT31_INPUT=$(realpath -e -- "$3")
cache=$(realpath -e -- "$4")
extra=$(realpath -e -- "$5")
export R92_WORK_ROOT
R92_WORK_ROOT=$(realpath -m -- "$6")
rel=7.2.15-mipad2-integrated-r92
src=48ef7933acd2a45f09ecb8949a33c60b5bba6a64
if [[ -e "$6" || -L "$6" || -e "$R92_WORK_ROOT" || -L "$R92_WORK_ROOT" ]]; then
    printf 'Reuse of existing output is not supported: %s\n' "$6" >&2; exit 3
fi
[[ -f "$m" && -d "$R92_LPAT31_INPUT" && -d "$cache" && -d "$extra" ]]
for f in mipad2-72-lpat31.tar.zst manifest.json; do
    test -f "$R92_LPAT31_INPUT/$f"
    test ! -L "$R92_LPAT31_INPUT/$f"
done
printf '%s  %s\n' \
    6026f23977b94d2250a9436a5355f6c334e7175e8c52290ffb6deb2fae829ab1 "$R92_LPAT31_INPUT/mipad2-72-lpat31.tar.zst" \
    25f94e54c12627bbb2cccac5c50959e0c6c54607713f0a7996d86572f1dd719a "$R92_LPAT31_INPUT/manifest.json" | sha256sum -c -
# Reject wrong or relabelled packages before reserving the output or launching QEMU.
python3 -B "$scripts/resolve_kernel_artifact.py" verify \
    --manifest "$m" --expected-source-commit "$src" --expected-sha256 "$p" \
    --require-format source-ci --require-family 7.2 >/dev/null
python3 -B - "$m" "$rel" <<'PY'
import json,sys
from pathlib import Path
m,r=sys.argv[1:]
if json.loads(Path(m).read_bytes())["kernelrelease"]!=r:
    raise SystemExit("not the exact isolated R92 ALPM")
PY
mkdir -m 700 -- "$R92_WORK_ROOT"
export R92_VM_SDK=''
log="$R92_WORK_ROOT/sdk.log"
R92_VM_SDK=$(bash "$scripts/prepare-sdk.sh" "$cache" "$extra" 2>"$log")
cleanup() {
    local rc=$?
    if [[ "$R92_VM_SDK" == /dev/shm/mipad2-r92-vm-sdk.???????? && "$R92_VM_SDK" = "$(realpath -e -- "$R92_VM_SDK")" ]]; then
        find -P "$R92_VM_SDK" -xdev -depth -delete
    fi
    exit "$rc"
}
trap cleanup EXIT
alpm="$R92_WORK_ROOT/alpm"
btr="$R92_WORK_ROOT/btrfs"
mkdir -m 700 -- "$alpm" "$btr"
bash "$scripts/boot-r92-lab-vm.sh" "$m" "$src" "$p" "$alpm"
bundle="$alpm/mipad2-r92-kernel-trial.tar"
python3 -B "$scripts/export_mipad2_trial_bundle.py" "$m" "$src" "$p" "$alpm" "$bundle" --profile r92
bs=$(sha256sum "$bundle"); bs=$(cut -d ' ' -f 1 <<<"$bs")
ks=$(sed -n 's/^KERNEL_SHA256=\([a-f0-9]\{64\}\)$/\1/p' "$alpm/input.txt")
[[ "$ks" =~ ^[a-f0-9]{64}$ ]]
python3 -B "$scripts/verify-r92-lab-cms.py" "$m" "$p" "$bundle" "$bs" "$ks" "$alpm/independent-r92-cms.json"
bash "$scripts/verify-r92-btrfs-oneshot.sh" "$btr" "$bundle" "$bs" "$p" "$ks"
printf 'R92_REPLAY_PACKAGE=%s\nR92_REPLAY_KERNEL=%s\nR92_REPLAY_TRIAL=%s\nNO_PHYSICAL_DEVICE_ACCESS=1\n' "$p" "$ks" "$bs" \
    | tee "$R92_WORK_ROOT/pass.txt"
