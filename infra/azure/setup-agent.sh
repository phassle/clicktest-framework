#!/usr/bin/env bash
# setup-agent.sh: makes a Target a machine where the coding agent develops and runs
# the Click tests on the same machine (issue #67). Sends setup-agent.ps1 to the Target
# over SSH and runs it there as the SSH user. Idempotent: run it again at any time.
#
# Usage: infra/azure/setup-agent.sh <user@host | ssh://user@host>
#   e.g. infra/azure/setup-agent.sh agent@vm-appqapoc-01
#
# Run it once to install the tools, then do the two logins it lists (they are
# interactive, so a person does them), then run it again to clone the repos and
# check everything. See "Agent on the Target" in infra/azure/README.md.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $# -ne 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi

address="${1#ssh://}"

# -EncodedCommand (UTF-16LE, base64) is the one way to send a multi-line script
# through the Target's PowerShell-over-SSH shell with every quote intact; piping it
# to `powershell -Command -` runs it line by line and breaks multi-line blocks.
encoded="$(iconv -f UTF-8 -t UTF-16LE "$here/setup-agent.ps1" | base64 | tr -d '\n')"

# Windows PowerShell writes progress records as CLIXML on stderr when it has no
# console; drop those lines and keep the rest of stderr.
ssh -o BatchMode=yes -o ConnectTimeout=15 "$address" \
  "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded" \
  2> >(grep -v -e '^#< CLIXML' -e '^<Objs' >&2)
