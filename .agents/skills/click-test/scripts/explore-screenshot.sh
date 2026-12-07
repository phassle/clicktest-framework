#!/usr/bin/env bash
# explore-screenshot.sh: takes a screenshot of the app started by
# explore-app.sh start and copies it to this checkout.
#
# Usage: explore-screenshot.sh [--out <path>]
# --out defaults to explore-screenshot.png in the repo root.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# With CLICKTEST_ENGINE=ps the Run command's PowerShell engine does it.
if [[ "${CLICKTEST_ENGINE:-}" == "ps" ]]; then
  exec "$here/../../../../clicktest" explore screenshot "$@"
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
      echo "Usage: explore-screenshot.sh [--out <path>]" >&2
      exit 5 ;;
  esac
done

cmd_explore_screenshot "$output_flag" "$CLICKTEST_REPO_ROOT"
