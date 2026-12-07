#!/usr/bin/env bash
# Shared helpers for the four explore scripts (ticket #48, Spec #40 "The
# agent": "Four explore scripts take the Target and do one thing each").
# Anything that touches the app's window must run inside the Desktop
# session; this file reuses clicktest run's own mechanism for reaching it
# (the InteractiveToken scheduled task -- common.sh/run.sh's
# ssh_exec/ssh_write_remote_file/schtasks_create_command/remote_path_exists/
# remote_read_file) rather than inventing a second one, through
# run_in_desktop_session below. The per-operation PowerShell bodies live
# alongside run.sh's own templates: lib/clicktest/explore_launch.ps1,
# explore_screenshot.ps1, explore_tree.ps1, explore_act.ps1 -- see
# docs/adr/0009-click-test-pattern-and-explore-scripts.md for what was
# measured live while building these.
#
# Requires common.sh and run.sh (for ssh_exec, ssh_exec_script,
# ssh_write_remote_file, ssh_send_archive, scp_fetch_evidence,
# remote_path_exists, remote_read_file, render_template, run_id_random_suffix,
# run_local_build) to already be sourced, and CLICKTEST_LIB_DIR set.

readonly EXPLORE_REMOTE_BASE_DIR='C:/clicktest/explore'
# The solution to build and the app to launch, from clicktest.config (which
# run.sh has already loaded).
readonly EXPLORE_SLN_NAME="$RUN_SLN_NAME"
readonly EXPLORE_EXE_RELATIVE_PATH="${CLICKTEST_APP_EXE:-}"
readonly EXPLORE_DB_NAME='explore.db'
readonly EXPLORE_STATE_DIRNAME='.clicktest-explore'
readonly EXPLORE_DESKTOP_TASK_TIMEOUT_SECONDS=40

# generate_explore_id [RANDOM_SUFFIX]
# A short id for one "explore-app.sh start" session: used as the Target's
# per-session folder name (ssh:// mode) or the local scratch folder name
# (local mode), so two explorations never collide. RANDOM_SUFFIX is
# injectable for a deterministic id in tests; cmd_explore_app_start calls
# this with no argument, so it defaults to real randomness.
generate_explore_id() {
  local random_suffix="${1:-$(run_id_random_suffix)$(run_id_random_suffix)}"
  echo "explore-${random_suffix}"
}

# explore_state_path REPO_DIR
# Where "explore-app.sh start" records the running session for the other
# three scripts to find (ticket #38's named risk -- "the agent cannot keep
# track of the app's state between separate script calls" -- answered by
# writing the small amount of state that matters, the Target, the remote
# working directory and the app's process id, to one local file instead).
# Gitignored, like evidence/.
explore_state_path() {
  local repo_dir="$1"
  echo "$repo_dir/$EXPLORE_STATE_DIRNAME/state"
}

# write_explore_state STATE_FILE EXPLORE_ID TARGET REMOTE_DIR PID
write_explore_state() {
  local state_file="$1" explore_id="$2" target="$3" remote_dir="$4" pid="$5"
  mkdir -p "$(dirname "$state_file")"
  {
    echo "EXPLORE_ID=$explore_id"
    echo "TARGET=$target"
    echo "REMOTE_DIR=$remote_dir"
    echo "PID=$pid"
  } > "$state_file"
}

# read_explore_state STATE_FILE
# Sets the globals EXPLORE_STATE_EXPLORE_ID, EXPLORE_STATE_TARGET,
# EXPLORE_STATE_REMOTE_DIR and EXPLORE_STATE_PID. Fails (and prints nothing)
# when STATE_FILE does not exist, so a caller can give one clear message
# ("no app is running") rather than this function's own.
read_explore_state() {
  local state_file="$1"
  if [[ ! -f "$state_file" ]]; then
    return 1
  fi
  EXPLORE_STATE_EXPLORE_ID=""
  EXPLORE_STATE_TARGET=""
  EXPLORE_STATE_REMOTE_DIR=""
  EXPLORE_STATE_PID=""
  local line
  while IFS= read -r line; do
    case "$line" in
      EXPLORE_ID=*) EXPLORE_STATE_EXPLORE_ID="${line#EXPLORE_ID=}" ;;
      TARGET=*) EXPLORE_STATE_TARGET="${line#TARGET=}" ;;
      REMOTE_DIR=*) EXPLORE_STATE_REMOTE_DIR="${line#REMOTE_DIR=}" ;;
      PID=*) EXPLORE_STATE_PID="${line#PID=}" ;;
    esac
  done < "$state_file"
  [[ -n "$EXPLORE_STATE_TARGET" && -n "$EXPLORE_STATE_REMOTE_DIR" && -n "$EXPLORE_STATE_PID" ]]
}

# validate_today_arg VALUE
# VALUE (the --today flag) must be a date in the form YYYY-MM-DD, the same
# grammar FrontDesk.Core's AppOptions.Parse enforces, so a malformed value
# is rejected here rather than reaching the app as a confusing runtime error.
validate_today_arg() {
  [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
}

# validate_explore_action VALUE
# The three actions explore-act.sh supports (Spec #40, user story 19:
# "clicks, types into or reads an element").
validate_explore_action() {
  [[ "$1" == "click" || "$1" == "type" || "$1" == "read" ]]
}

# render_explore_script TEMPLATE_FILE TOKEN=VALUE [TOKEN=VALUE ...]
# Like render_template, but concatenates explore_window.ps1
# (Find-ExploreWindow, shared by every explore body that needs to find the
# app's window by its process id) ahead of TEMPLATE_FILE first -- the same
# pattern restore.sh already uses for restore_judge.ps1/restore_probe.ps1
# (see common.sh's own note on how .ps1 files are sent to the Target: each
# stays its own file in this checkout and is combined only as text sent
# over SSH, never installed on the Target as separate files PowerShell
# could dot-source). Every explore_*.ps1 body is rendered through this, not
# render_template, since every one of them calls Find-ExploreWindow.
render_explore_script() {
  local template_file="$1"
  shift
  local combined
  combined="$(cat "$CLICKTEST_LIB_DIR/explore_window.ps1" "$template_file")"
  if ! render_template_text "$combined" "$@"; then
    echo "render_explore_script: an unresolved {{...}} placeholder remains in $template_file" >&2
    return 1
  fi
}

# base64_encode_text TEXT
# Encodes TEXT for safe embedding in a rendered PowerShell template
# ({{TEXT_VALUE_B64}} in explore_act.ps1): render_template is a plain string
# substitution with no quoting of its own, so a search term containing a
# quote or a newline would otherwise break the script it is substituted
# into. The PowerShell side decodes it with
# [Convert]::FromBase64String + UTF8 before using it.
base64_encode_text() {
  printf '%s' "$1" | base64 | tr -d '\n'
}

# wrap_desktop_script SCRIPT_TEXT EXITCODE_FILE ERROR_FILE DONE_MARKER
# Wraps SCRIPT_TEXT so it always leaves DONE_MARKER behind, even when it
# throws -- otherwise run_in_desktop_session's poll loop below would wait
# out its own timeout on an ordinary PowerShell error instead of reporting
# it immediately. EXITCODE_FILE is "0" on success, "1" on a caught
# exception, whose message lands in ERROR_FILE.
wrap_desktop_script() {
  local script_text="$1" exitcode_file="$2" error_file="$3" done_marker="$4"
  printf '%s\n' \
    "\$ErrorActionPreference = 'Stop'" \
    "try {" \
    "$script_text" \
    "  Set-Content -LiteralPath '$exitcode_file' -Value 0 -NoNewline" \
    "} catch {" \
    "  \$_.Exception.Message | Out-File -LiteralPath '$error_file' -Encoding utf8" \
    "  Set-Content -LiteralPath '$exitcode_file' -Value 1 -NoNewline" \
    "}" \
    "New-Item -Path '$done_marker' -ItemType File -Force | Out-Null"
}

# run_in_desktop_session TARGET SCRIPT_TEXT REMOTE_DIR [TIMEOUT_SECONDS]
# Runs SCRIPT_TEXT where it can see and act on the app's window: directly,
# with no scheduled task, for "local" (the caller already is the Desktop
# session, same as clicktest run's local mode); through a per-call
# InteractiveToken scheduled task for "ssh://" (a plain SSH command runs
# outside the Desktop session -- Session 0 isolation -- and could not see
# the window at all; see docs/research/desktop-session-over-ssh.md and
# docs/adr/0003-run-over-ssh.md, whose task mechanism this reuses via
# task_name_for_run/schtasks_create_command/ssh_write_remote_file/
# remote_path_exists/remote_read_file, already sourced from run.sh).
# Prints SCRIPT_TEXT's captured error (if any) to stderr and returns 1 on
# failure, 4 on a timeout waiting for the task, 0 on success.
run_in_desktop_session() {
  local target="$1" script_text="$2" remote_dir="$3" timeout_seconds="${4:-$EXPLORE_DESKTOP_TASK_TIMEOUT_SECONDS}"

  if [[ "$target" == "local" ]]; then
    if ! ssh_exec_script "$target" "$script_text"; then
      echo "The action failed. See the output above." >&2
      return 1
    fi
    return 0
  fi

  local exitcode_file="$remote_dir/exitcode.txt"
  local error_file="$remote_dir/error.txt"
  local done_marker="$remote_dir/done.txt"
  local task_script_path="$remote_dir/task.ps1"

  local wrapped
  wrapped="$(wrap_desktop_script "$script_text" "$exitcode_file" "$error_file" "$done_marker")"
  ssh_write_remote_file "$target" "$task_script_path" "$wrapped" >/dev/null

  local task_name
  task_name="$(task_name_for_run "explore-$(run_id_random_suffix)$(run_id_random_suffix)")"
  ssh_exec "$target" "$(schtasks_create_command "$task_name" "$task_script_path")" >/dev/null
  ssh_exec "$target" "schtasks /run /tn $task_name" >/dev/null

  local waited=0
  while ! remote_path_exists "$target" "$done_marker"; do
    if (( waited >= timeout_seconds )); then
      ssh_exec "$target" "schtasks /end /tn $task_name 2>\$null; schtasks /delete /tn $task_name /f 2>\$null" >/dev/null 2>&1 || true
      echo "Timed out after ${timeout_seconds}s waiting for the Desktop session task." >&2
      return 4
    fi
    sleep 1
    waited=$((waited + 1))
  done
  ssh_exec "$target" "schtasks /end /tn $task_name 2>\$null; schtasks /delete /tn $task_name /f 2>\$null" >/dev/null 2>&1 || true

  local code
  code="$(remote_read_file "$target" "$exitcode_file")"
  if [[ "$code" != "0" ]]; then
    local message
    message="$(remote_read_file "$target" "$error_file")"
    echo "The action failed: $message" >&2
    return 1
  fi
  return 0
}

# tar_working_tree REPO_DIR
# Streams REPO_DIR's working tree, uncommitted changes included, as a tar
# archive on stdout (for explore-app.sh start to send with
# ssh_send_archive): unlike clicktest run's ssh:// mode, exploring a feature
# is normal mid-development, before a commit exists to push (ticket #36:
# the Click test, and the exploring that leads to it, comes only after the
# ticket's unit tests are green -- the code under exploration need not be
# pushed, or even committed, yet).
#
# COPYFILE_DISABLE=1 stops macOS's bsdtar from also writing an AppleDouble
# "._<name>" sidecar file per entry (its holder for extended attributes and
# the resource fork, meaningless on Windows): measured live while building
# this ticket, Windows' bsdtar happily extracts them as ordinary files, and
# dotnet build's default "**/*.cs" glob then picks them up too, failing the
# build with CS2015 ("is a binary file instead of a text file"). See
# docs/adr/0009-click-test-pattern-and-explore-scripts.md.
tar_working_tree() {
  local repo_dir="$1"
  (
    cd "$repo_dir" || exit 125
    COPYFILE_DISABLE=1 tar -cf - \
      --exclude='.git' --exclude='evidence' --exclude='bin' --exclude='obj' \
      --exclude="$EXPLORE_STATE_DIRNAME" --exclude='.claude' \
      .
  )
}

# resolve_explore_remote_dir TARGET EXPLORE_ID REPO_DIR
# "ssh://" mode works in its own folder on the Target
# (C:/clicktest/explore/<id>, namespaced away from clicktest run's own
# C:/clicktest/runs/<run-id>); "local" mode -- the caller already is the
# Target -- uses a folder in the caller's own checkout instead, so a build
# has somewhere to put its output without one explore session colliding
# with another's.
resolve_explore_remote_dir() {
  local target="$1" explore_id="$2" repo_dir="$3"
  if [[ "$target" == "local" ]]; then
    echo "$repo_dir/$EXPLORE_STATE_DIRNAME/$explore_id"
  else
    echo "$EXPLORE_REMOTE_BASE_DIR/$explore_id"
  fi
}

# --- Target-touching command bodies --------------------------------------
# Each needs a real Target (or a real Windows machine, for "local") to
# verify for real; see docs/adr/0009-click-test-pattern-and-explore-scripts.md
# for what was measured live while building these against vm-appqapoc-01.
# Their own branching (argument validation, the state-file-missing message)
# is unit-tested with run_in_desktop_session and the sync/build steps faked
# out -- tests/clicktest/explore_cmd_test.sh -- the same way
# tests/clicktest/run_cmd_test.sh fakes out run_probe for cmd_run.

# cmd_explore_app_start TARGET_FLAG DATABASE_FLAG TODAY_FLAG [REPO_DIR]
# Implements "explore-app.sh start": builds the app (sending the current
# working tree first in ssh:// mode; see tar_working_tree), copies the given
# database to a private working copy so repeated exploration never mutates
# a checked-in fixture (the same reason tests/FrontDesk.ClickTests/Shared/
# FixtureDatabase.cs copies it for a Click test), launches it inside the
# Desktop session, and records the session in explore_state_path so the
# other three scripts can find it.
cmd_explore_app_start() {
  local target_flag="$1" database_flag="$2" today_flag="$3" repo_dir="${4:-.}"

  local target
  target="$(resolve_target "$target_flag")" || exit $?
  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi
  if [[ -z "$database_flag" ]]; then
    echo "--database <path> is required." >&2
    exit 5
  fi
  if [[ -n "$today_flag" ]] && ! validate_today_arg "$today_flag"; then
    echo "Malformed --today: '$today_flag'. It must be a date in the form YYYY-MM-DD." >&2
    exit 5
  fi

  local explore_id
  explore_id="$(generate_explore_id)"
  local remote_dir
  remote_dir="$(resolve_explore_remote_dir "$target" "$explore_id" "$repo_dir")"

  if [[ "$target" == "local" ]]; then
    mkdir -p "$remote_dir"
    if ! run_local_build "$repo_dir" "$EXPLORE_SLN_NAME" > "$remote_dir/build-output.log" 2>&1; then
      echo "Build failed. See $remote_dir/build-output.log." >&2
      exit 2
    fi
    cp "$repo_dir/$database_flag" "$remote_dir/$EXPLORE_DB_NAME"
  else
    ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$remote_dir' | Out-Null" >/dev/null
    if ! tar_working_tree "$repo_dir" | ssh_send_archive "$target" "$remote_dir"; then
      echo "Could not send the working tree to the Target at '$target'." >&2
      exit 3
    fi
    local build_script
    build_script="$(render_template "$CLICKTEST_LIB_DIR/run_build.ps1" "REMOTE_DIR=$remote_dir" "SLN_NAME=$EXPLORE_SLN_NAME" \
      "BUILD_TIMEOUT_SECONDS=$RUN_DEFAULT_TIMEOUT_SECONDS" "BUILD_TIMEOUT_EXIT_CODE=$RUN_BUILD_TIMEOUT_EXIT_CODE" \
      "BUILD_TIMEOUT_MARKER=$RUN_BUILD_TIMEOUT_MARKER")"
    local build_output
    if ! build_output="$(ssh_exec_script "$target" "$build_script" 2>&1)"; then
      echo "Build failed on the Target:" >&2
      echo "$build_output" >&2
      exit 2
    fi
    ssh_exec "$target" "Copy-Item -LiteralPath '$remote_dir/$database_flag' -Destination '$remote_dir/$EXPLORE_DB_NAME' -Force" >/dev/null
  fi

  local app_args="--database \"$remote_dir/$EXPLORE_DB_NAME\""
  if [[ -n "$today_flag" ]]; then
    app_args="$app_args --today $today_flag"
  fi

  local pid_file="$remote_dir/app.pid"
  local launch_script
  launch_script="$(render_explore_script "$CLICKTEST_LIB_DIR/explore_launch.ps1" \
    "REMOTE_DIR=$remote_dir" "EXE_PATH=$remote_dir/$EXPLORE_EXE_RELATIVE_PATH" \
    "APP_ARGS=$app_args" "PID_FILE=$pid_file")"

  if ! run_in_desktop_session "$target" "$launch_script" "$remote_dir"; then
    exit 3
  fi

  local pid
  pid="$(remote_read_file "$target" "$pid_file")"
  if [[ -z "$pid" ]]; then
    echo "The app did not report its process id." >&2
    exit 3
  fi

  write_explore_state "$(explore_state_path "$repo_dir")" "$explore_id" "$target" "$remote_dir" "$pid"
  echo "Started: process $pid on '$target', working directory $remote_dir."
  exit 0
}

# cmd_explore_app_stop [REPO_DIR]
# Implements "explore-app.sh stop": ends the process explore-app.sh start
# recorded (taskkill needs no Desktop session, so this never goes through
# run_in_desktop_session) and removes both the Target-side (or local
# scratch) working directory and the local state file.
cmd_explore_app_stop() {
  local repo_dir="${1:-.}"
  local state_file
  state_file="$(explore_state_path "$repo_dir")"

  if ! read_explore_state "$state_file"; then
    echo "No app is running. Start one with 'explore-app.sh start' first." >&2
    exit 5
  fi

  ssh_exec "$EXPLORE_STATE_TARGET" "taskkill /PID $EXPLORE_STATE_PID /T /F" >/dev/null 2>&1 || true
  ssh_exec "$EXPLORE_STATE_TARGET" "Remove-Item -Recurse -Force '$EXPLORE_STATE_REMOTE_DIR' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  rm -f "$state_file"
  echo "Stopped: process $EXPLORE_STATE_PID on '$EXPLORE_STATE_TARGET'."
  exit 0
}

# cmd_explore_screenshot OUTPUT_FLAG [REPO_DIR]
# Implements "explore-screenshot.sh": captures the running app's window and
# copies the PNG back to OUTPUT_FLAG (default: ./explore-screenshot.png in
# REPO_DIR).
cmd_explore_screenshot() {
  local output_flag="$1" repo_dir="${2:-.}"
  local output_path="${output_flag:-$repo_dir/explore-screenshot.png}"

  local state_file
  state_file="$(explore_state_path "$repo_dir")"
  if ! read_explore_state "$state_file"; then
    echo "No app is running. Start one with 'explore-app.sh start' first." >&2
    exit 5
  fi

  local remote_output="$EXPLORE_STATE_REMOTE_DIR/screenshot.png"
  local script
  script="$(render_explore_script "$CLICKTEST_LIB_DIR/explore_screenshot.ps1" \
    "PID_FILE=$EXPLORE_STATE_REMOTE_DIR/app.pid" "OUTPUT_PATH=$remote_output")"

  if ! run_in_desktop_session "$EXPLORE_STATE_TARGET" "$script" "$EXPLORE_STATE_REMOTE_DIR"; then
    exit 1
  fi

  if [[ "$EXPLORE_STATE_TARGET" == "local" ]]; then
    cp "$remote_output" "$output_path"
  else
    scp_fetch_evidence "$EXPLORE_STATE_TARGET" "$remote_output" "$output_path" >/dev/null
  fi
  echo "Screenshot: $output_path"
  exit 0
}

# cmd_explore_tree OUTPUT_FLAG [REPO_DIR]
# Implements "explore-tree.sh": dumps the running app's UI Automation tree
# and copies the text file back to OUTPUT_FLAG (default:
# ./explore-tree.txt in REPO_DIR), then prints it so the caller sees it
# immediately without a second read.
cmd_explore_tree() {
  local output_flag="$1" repo_dir="${2:-.}"
  local output_path="${output_flag:-$repo_dir/explore-tree.txt}"

  local state_file
  state_file="$(explore_state_path "$repo_dir")"
  if ! read_explore_state "$state_file"; then
    echo "No app is running. Start one with 'explore-app.sh start' first." >&2
    exit 5
  fi

  local remote_output="$EXPLORE_STATE_REMOTE_DIR/tree.txt"
  local script
  script="$(render_explore_script "$CLICKTEST_LIB_DIR/explore_tree.ps1" \
    "PID_FILE=$EXPLORE_STATE_REMOTE_DIR/app.pid" "OUTPUT_PATH=$remote_output")"

  if ! run_in_desktop_session "$EXPLORE_STATE_TARGET" "$script" "$EXPLORE_STATE_REMOTE_DIR"; then
    exit 1
  fi

  if [[ "$EXPLORE_STATE_TARGET" == "local" ]]; then
    cp "$remote_output" "$output_path"
  else
    scp_fetch_evidence "$EXPLORE_STATE_TARGET" "$remote_output" "$output_path" >/dev/null
  fi
  cat "$output_path"
  echo "Tree dump: $output_path"
  exit 0
}

# cmd_explore_act AUTOMATION_ID ACTION TEXT_FLAG [REPO_DIR]
# Implements "explore-act.sh": clicks, types into or reads AUTOMATION_ID in
# the running app's window. Prints the result ("OK" for click/type, or the
# read value) to stdout.
cmd_explore_act() {
  local automation_id="$1" action="$2" text_flag="$3" repo_dir="${4:-.}"

  if [[ -z "$automation_id" ]]; then
    echo "An AutomationId is required." >&2
    exit 5
  fi
  if ! validate_explore_action "$action"; then
    echo "Malformed action: '$action'. Use click, type or read." >&2
    exit 5
  fi
  if [[ "$action" == "type" && -z "$text_flag" ]]; then
    echo "--text <value> is required for the 'type' action (an empty search is still text: pass --text '')." >&2
    exit 5
  fi

  local state_file
  state_file="$(explore_state_path "$repo_dir")"
  if ! read_explore_state "$state_file"; then
    echo "No app is running. Start one with 'explore-app.sh start' first." >&2
    exit 5
  fi

  local remote_result="$EXPLORE_STATE_REMOTE_DIR/act-result.txt"
  local text_b64
  text_b64="$(base64_encode_text "${text_flag:-}")"
  local script
  script="$(render_explore_script "$CLICKTEST_LIB_DIR/explore_act.ps1" \
    "PID_FILE=$EXPLORE_STATE_REMOTE_DIR/app.pid" "AUTOMATION_ID=$automation_id" \
    "ACTION=$action" "TEXT_VALUE_B64=$text_b64" "RESULT_PATH=$remote_result")"

  if ! run_in_desktop_session "$EXPLORE_STATE_TARGET" "$script" "$EXPLORE_STATE_REMOTE_DIR"; then
    exit 1
  fi

  remote_read_file "$EXPLORE_STATE_TARGET" "$remote_result"
  echo
  exit 0
}
