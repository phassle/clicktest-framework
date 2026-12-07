#!/usr/bin/env bash
# explore-act.sh: clicks, types into or reads one element of the app started
# by explore-app.sh start, found by its AutomationId.
#
# Usage: explore-act.sh --id <AutomationId> --action click|type|read [--text <value>]
# --text is required for the "type" action. With CLICKTEST_ENGINE=ps,
# --text '' clears the field.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# With CLICKTEST_ENGINE=ps the Run command's PowerShell engine does it.
if [[ "${CLICKTEST_ENGINE:-}" == "ps" ]]; then
  exec "$here/../../../../clicktest" explore act "$@"
fi
# shellcheck source=_bootstrap.sh
source "$here/_bootstrap.sh"

id_flag=""
action_flag=""
text_flag=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --id)
      [[ $# -ge 2 ]] || { echo "--id needs a value." >&2; exit 5; }
      id_flag="$2"; shift 2 ;;
    --action)
      [[ $# -ge 2 ]] || { echo "--action needs a value." >&2; exit 5; }
      action_flag="$2"; shift 2 ;;
    --text)
      [[ $# -ge 2 ]] || { echo "--text needs a value." >&2; exit 5; }
      text_flag="$2"; shift 2 ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: explore-act.sh --id <AutomationId> --action click|type|read [--text <value>]" >&2
      exit 5 ;;
  esac
done

# An empty --text '' looks the same here as no --text, so "type" cannot
# clear a field.
cmd_explore_act "$id_flag" "$action_flag" "$text_flag" "$CLICKTEST_REPO_ROOT"
