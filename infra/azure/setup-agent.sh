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
# shellcheck source=lib/target.sh
source "$here/lib/target.sh"

if [[ $# -ne 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  print_help "${BASH_SOURCE[0]}" >&2
  exit 2
fi

run_ps_file_on_target "$1" "$here/setup-agent.ps1"
