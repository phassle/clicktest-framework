#!/usr/bin/env bash
# explore-tree.sh: dumps the UI Automation tree of the app window started by
# explore-app.sh start -- control type, name, AutomationId, state and bounds
# for every element (Spec #40, user story 18) -- prints it, and brings the
# text file back to the caller's own checkout.
#
# Usage: explore-tree.sh [--out <path>]
# --out defaults to ./explore-tree.txt in the repo root.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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
