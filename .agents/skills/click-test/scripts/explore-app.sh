#!/usr/bin/env bash
# explore-app.sh: starts and stops the app with a given start state. The
# other explore scripts act on the app this one started.
#
# Usage:
#   explore-app.sh start --database <path> [--today <YYYY-MM-DD>] [--target <local|ssh://user@host[:port]>]
#   explore-app.sh stop
#
# --database is relative to the repo root (e.g. fixtures/front-desk/front-desk.db).
# --target falls back to CLICKTEST_TARGET, like the top-level `clicktest`.
# "stop" acts on the Target that "start" recorded, whatever --target says.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# With CLICKTEST_ENGINE=ps the Run command's PowerShell engine does it.
if [[ "${CLICKTEST_ENGINE:-}" == "ps" ]]; then
  exec "$here/../../../../clicktest" explore "$@"
fi
# shellcheck source=_bootstrap.sh
source "$here/_bootstrap.sh"

usage() {
  cat <<'EOF' >&2
Usage: explore-app.sh start --database <path> [--today <YYYY-MM-DD>] [--target <local|ssh://user@host[:port]>]
       explore-app.sh stop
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
