#!/usr/bin/env bash
# Sets the screen size of the Target's Desktop session (default 1280x1024):
#
#   infra/azure/set-resolution.sh agent@vm-appqapoc-01            # 1280x1024
#   infra/azure/set-resolution.sh agent@vm-appqapoc-01 1600 900
#
# `./clicktest check --target ssh://agent@vm-appqapoc-01` then reports the
# new size. The work is in set-resolution.ps1, sent as -EncodedCommand (see
# run-on-target.sh for why).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
address="${1:?Usage: set-resolution.sh <user@host> [width] [height]}"
address="${address#ssh://}"
width="${2:-1280}"
height="${3:-1024}"
[[ "$width" =~ ^[0-9]+$ && "$height" =~ ^[0-9]+$ ]] || { echo "Width and height must be whole numbers" >&2; exit 5; }

# The script as a script block, called with the size as its arguments.
wrapped="& { $(cat "$here/set-resolution.ps1")
} -Width $width -Height $height"
encoded="$(printf '%s' "$wrapped" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\n')"

ssh -o BatchMode=yes -o ConnectTimeout=15 "$address" \
  "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded" \
  2> >(grep -v -e '^#< CLIXML' -e '^<Objs' >&2)
