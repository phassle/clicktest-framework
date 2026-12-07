#!/usr/bin/env bash
# Sets the screen size of the Target's Desktop session (default 1280x1024):
#
#   infra/azure/set-resolution.sh agent@vm-appqapoc-01            # 1280x1024
#   infra/azure/set-resolution.sh agent@vm-appqapoc-01 1600 900
#
# `./clicktest check --target ssh://agent@vm-appqapoc-01` then reports the
# new size. It sends the Run command's PowerShell engine (lib/clicktest/win)
# to a folder of its own under C:/clicktest/runs, runs its set-resolution
# there and removes the folder. The engine makes the change in the Desktop
# session, which an SSH shell cannot reach, and prints before and after.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
address="${1:?Usage: set-resolution.sh <user@host> [width] [height]}"
address="${address#ssh://}"
width="${2:-1280}"
height="${3:-1024}"
[[ "$width" =~ ^[0-9]+$ && "$height" =~ ^[0-9]+$ ]] || { echo "Width and height must be whole numbers" >&2; exit 5; }

target() { ssh -o BatchMode=yes -o ConnectTimeout=15 "$address" "$@"; }

dir="C:/clicktest/runs/set-resolution-$(date -u +%Y%m%dT%H%M%SZ)-$RANDOM"
target "New-Item -ItemType Directory -Force -Path '$dir' | Out-Null"
COPYFILE_DISABLE=1 tar -cf - -C "$repo" lib/clicktest/win | target "tar -xf - -C '$dir'"
status=0
target "powershell -NoProfile -ExecutionPolicy Bypass -File '$dir/lib/clicktest/win/Clicktest.ps1' set-resolution -Width $width -Height $height -WorkDir '$dir/work'; exit \$LASTEXITCODE" || status=$?
target "Remove-Item -Recurse -Force '$dir' -ErrorAction SilentlyContinue" || true
exit "$status"
