#!/usr/bin/env bash
# explore-act.sh: clicks, types into or reads a value from one element of
# the app window started by explore-app.sh start, found by its AutomationId
# (Spec #40, user story 19).
#
# Usage: explore-act.sh --id <AutomationId> --action click|type|read [--text <value>]
# --text is required (and may be empty, pass --text '') for the "type" action.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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

# cmd_explore_act requires --text for the "type" action; an explicitly empty
# value (--text '') is indistinguishable here from an omitted one, so an
# empty search is better typed via explore-tree.sh/explore-app.sh's own
# --today-style flags than through this script. See known-limitations.md.
cmd_explore_act "$id_flag" "$action_flag" "$text_flag" "$CLICKTEST_REPO_ROOT"
