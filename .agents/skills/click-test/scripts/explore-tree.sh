#!/usr/bin/env bash
# explore-tree.sh: prints the UI Automation tree of the app started by
# explore-app.sh start (control type, name, AutomationId, enabled state and
# bounds for every element) and copies the text file to this checkout.
#
# Usage: explore-tree.sh [--out <path>]
# --out defaults to explore-tree.txt in the repo root.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# With CLICKTEST_ENGINE=ps the Run command's PowerShell engine does it.
if [[ "${CLICKTEST_ENGINE:-}" == "ps" ]]; then
  exec "$here/../../../../clicktest" explore tree "$@"
fi
# shellcheck source=_bootstrap.sh
source "$here/_bootstrap.sh"

output_flag=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)
      [[ $# -ge 2 ]] || { echo "--out needs a value." >&2; exit 5; }
      output_flag="$2"; shift 2 ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: explore-tree.sh [--out <path>]" >&2
      exit 5 ;;
  esac
done

cmd_explore_tree "$output_flag" "$CLICKTEST_REPO_ROOT"
