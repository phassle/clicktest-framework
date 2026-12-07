#!/usr/bin/env bash
# Runs a PowerShell script file on the Target over SSH:
#
#   infra/azure/run-on-target.sh agent@vm-appqapoc-01 path/to/script.ps1
#
# How it is sent: see run_ps_file_on_target in lib/target.sh. Exits with the
# script's own exit code.
#
# The script runs in the SSH session, not in the Desktop session: it can
# install and build, but it cannot open a window. To act on the desktop it
# must start a scheduled task with /it (see lib/clicktest/win/Desktop.ps1).
set -euo pipefail
# shellcheck source=lib/target.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/target.sh"

address="${1:?Usage: run-on-target.sh <user@host> <script.ps1>}"
script="${2:?Usage: run-on-target.sh <user@host> <script.ps1>}"
[[ -f "$script" ]] || { echo "No such file: $script" >&2; exit 5; }

run_ps_file_on_target "$address" "$script"
