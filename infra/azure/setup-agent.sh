#!/usr/bin/env bash
# setup-agent.sh: sets up a Target so that a coding agent can develop and run
# the Click tests on that same machine. Sends setup-agent.ps1 to the Target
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

# Sent as -EncodedCommand (see run-on-target.sh for why).
encoded="$(iconv -f UTF-8 -t UTF-16LE "$here/setup-agent.ps1" | base64 | tr -d '\n')"

# Drop PowerShell's CLIXML progress records from stderr and keep the rest.
ssh -o BatchMode=yes -o ConnectTimeout=15 "$address" \
  "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded" \
  2> >(grep -v -e '^#< CLIXML' -e '^<Objs' >&2)
