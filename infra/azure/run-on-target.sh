#!/usr/bin/env bash
# Runs a PowerShell script file on the Target over SSH:
#
#   infra/azure/run-on-target.sh agent@vm-appqapoc-01 path/to/script.ps1
#
# The file is sent as -EncodedCommand (UTF-16LE, base64). The Target's SSH
# shell is Windows PowerShell 5.1: an inline command with nested quotes
# breaks there, and `powershell -Command -` runs stdin line by line, which
# breaks multi-line blocks. PowerShell's progress records (CLIXML) are
# filtered out of stderr. Exits with the script's own exit code.
#
# The script runs in the SSH session, not in the Desktop session: it can
# install and build, but it cannot open a window. To act on the desktop it
# must start a scheduled task with /it (see lib/clicktest/win/Desktop.ps1).
set -euo pipefail

address="${1:?Usage: run-on-target.sh <user@host> <script.ps1>}"
address="${address#ssh://}"
script="${2:?Usage: run-on-target.sh <user@host> <script.ps1>}"
[[ -f "$script" ]] || { echo "No such file: $script" >&2; exit 5; }

encoded="$(iconv -f UTF-8 -t UTF-16LE "$script" | base64 | tr -d '\n')"
ssh -o BatchMode=yes -o ConnectTimeout=15 "$address" \
  "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded" \
  2> >(grep -v -e '^#< CLIXML' -e '^<Objs' >&2)
