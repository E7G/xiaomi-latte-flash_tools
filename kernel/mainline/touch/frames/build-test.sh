#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Run only against a disposable upstream tree; never install on the host.
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 3 ]]
here=$(dirname "$(realpath -e "$0")")
archive=$(realpath -e "$1")
stock=$(realpath -e "$2")
out=$(realpath -m -- "$3")
[[ ! -e $3 && ! -L $3 ]]
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $archive" | sha256sum -c -
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export GIT_CEILING_DIRECTORIES="$work"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
tar --no-same-owner -xJf "$archive"
bash "$here/../../quick/mipad2" patch linux-7.4 review frames
echo 'bf11b7e4505b332c20f0b116db5d9d38e88a53e8f0d24650e7a8fddb500d9611  review/mipad2.patch' | sha256sum -c -
(cd linux-7.4; git apply ../review/mipad2.patch; sha256sum -c ../review/after.sha256)
bash "$here/../vm/test-kernel.sh" linux-7.4 build
bash "$here/test.sh" "$here/../vm" "$stock" build "$out"
(cd "$out"; echo '020a586ede8ca7df33673c5cdb4673954365bed9a1ad47e97d612bdbd65defd6  result.txt' | sha256sum -c -)
