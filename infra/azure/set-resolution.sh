#!/usr/bin/env bash
# Sets the Target's Desktop session to WIDTHxHEIGHT (default 1280x1024),
# saved for the console session (keeping it after a reboot is not yet
# checked). Run from the Mac:
#
#   infra/azure/set-resolution.sh agent@vm-appqapoc-01            # 1280x1024
#   infra/azure/set-resolution.sh agent@vm-appqapoc-01 1600 900
#
# Then `./clicktest check --target ssh://agent@vm-appqapoc-01` reports the
# new size. The work is in set-resolution.ps1; it is sent the same way as
# setup-agent.ps1: as -EncodedCommand, because Windows PowerShell 5.1 (the
# Target's SSH shell) breaks inline scripts with nested quotes.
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
