#!/usr/bin/env bash
# explore-app.sh: starts and stops the app with a given start state (Spec
# #40, user story 16). The only one of the four explore scripts with two
# subcommands, because starting and stopping share one piece of state (the
# running process) that the other three scripts (explore-screenshot.sh,
# explore-tree.sh, explore-act.sh) read but never change.
#
# Usage:
#   explore-app.sh start --database <path> [--today <YYYY-MM-DD>] [--target <local|ssh://user@host[:port]>]
#   explore-app.sh stop [--target <local|ssh://user@host[:port]>]
#
# --database is relative to the repo root (e.g. fixtures/front-desk/front-desk.db).
# --target falls back to CLICKTEST_TARGET, the same as the top-level `clicktest`.
# "stop" needs no flags beyond --target: it acts on whatever "start" recorded.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_bootstrap.sh
source "$here/_bootstrap.sh"

usage() {
  cat <<'EOF' >&2
Usage: explore-app.sh start --database <path> [--today <YYYY-MM-DD>] [--target <local|ssh://user@host[:port]>]
       explore-app.sh stop [--target <local|ssh://user@host[:port]>]
EOF
}

if [[ $# -eq 0 ]]; then
  echo "No subcommand given." >&2
  usage
  exit 5
fi

subcommand="$1"
shift

target_flag=""
database_flag=""
today_flag=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 ]] || { echo "--target needs a value." >&2; exit 5; }
      target_flag="$2"; shift 2 ;;
    --database)
      [[ $# -ge 2 ]] || { echo "--database needs a value." >&2; exit 5; }
      database_flag="$2"; shift 2 ;;
    --today)
      [[ $# -ge 2 ]] || { echo "--today needs a value." >&2; exit 5; }
      today_flag="$2"; shift 2 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 5 ;;
  esac
done

case "$subcommand" in
  start)
    cmd_explore_app_start "$target_flag" "$database_flag" "$today_flag" "$CLICKTEST_REPO_ROOT" ;;
  stop)
    cmd_explore_app_stop "$CLICKTEST_REPO_ROOT" ;;
  *)
    echo "Unknown subcommand: $subcommand" >&2
    usage
    exit 5 ;;
esac
