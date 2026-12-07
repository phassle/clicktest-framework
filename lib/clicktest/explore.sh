#!/usr/bin/env bash
# Shared helpers for the explore scripts: start the app on a Target, take a
# screenshot, dump the UI Automation tree and act on one element.
#
# Anything that touches the app's window must run in the Desktop session.
# run_in_desktop_session below does that with the same scheduled task as the
# Run command. The PowerShell bodies are the explore_*.ps1 files next to
# this one. See docs/adr/0009-click-test-pattern-and-explore-scripts.md.
#
# Needs common.sh and run.sh sourced first, and CLICKTEST_LIB_DIR set.

readonly EXPLORE_REMOTE_BASE_DIR='C:/clicktest/explore'
# The solution to build and the app to launch, from clicktest.config.
readonly EXPLORE_SLN_NAME="$RUN_SLN_NAME"
readonly EXPLORE_EXE_RELATIVE_PATH="${CLICKTEST_APP_EXE:-}"
readonly EXPLORE_DB_NAME='explore.db'
readonly EXPLORE_STATE_DIRNAME='.clicktest-explore'
readonly EXPLORE_DESKTOP_TASK_TIMEOUT_SECONDS=40

# generate_explore_id [RANDOM_SUFFIX]
# A short id for one explore session, used as its folder name. Pass
# RANDOM_SUFFIX to get a fixed id in tests.
generate_explore_id() {
  local random_suffix="${1:-$(run_id_random_suffix)$(run_id_random_suffix)}"
  echo "explore-${random_suffix}"
}

# explore_state_path REPO_DIR
# The local file where "explore-app.sh start" records the session, so the
# other explore scripts can find the running app. Gitignored.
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
# Sets EXPLORE_STATE_EXPLORE_ID, EXPLORE_STATE_TARGET,
# EXPLORE_STATE_REMOTE_DIR and EXPLORE_STATE_PID. Fails without a message
# when the file is missing or incomplete, so the caller prints its own.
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
# The --today value must be a date in the form YYYY-MM-DD.
validate_today_arg() {
  [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
}

# validate_explore_action VALUE
# The action must be click, type or read.
validate_explore_action() {
  [[ "$1" == "click" || "$1" == "type" || "$1" == "read" ]]
}

# render_explore_script TEMPLATE_FILE TOKEN=VALUE [TOKEN=VALUE ...]
# Like render_template, but puts explore_window.ps1 (Find-ExploreWindow) in
# front of TEMPLATE_FILE first. A script goes to the Target as one block of
# text, so there is no second file there to dot-source.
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
# render_template does no quoting, so text with a quote or a newline would
# break the script it lands in. explore_act.ps1 decodes it again.
base64_encode_text() {
  printf '%s' "$1" | base64 | tr -d '\n'
}

# wrap_desktop_script SCRIPT_TEXT EXITCODE_FILE ERROR_FILE DONE_MARKER
# Wraps SCRIPT_TEXT so it always leaves DONE_MARKER behind, also when it
# throws. Without that, an error would look like a timeout. EXITCODE_FILE
# gets 0 or 1, ERROR_FILE the error message.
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
# Runs SCRIPT_TEXT where it can see the app's window. On "local" the caller
# is already in the Desktop session, so it runs directly. Over ssh:// a
# plain SSH command runs outside the Desktop session and sees no window, so
# the script runs through a one-off scheduled task with /it (see
# docs/adr/0003-run-over-ssh.md).
# Returns 0 on success, 1 on failure (the error goes to stderr), 4 when the
# task does not finish in time.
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
# Writes REPO_DIR's working tree, uncommitted changes included, as a tar
# archive on stdout. Exploring happens mid-development, before there is a
# commit to push, so the working tree is sent and not a pushed commit.
#
# COPYFILE_DISABLE=1 stops macOS tar from adding a "._<name>" file per
# entry. Windows extracts those as ordinary files, and dotnet build then
# fails on them with CS2015.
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
# The session's working directory: C:/clicktest/explore/<id> on an ssh://
# Target, a folder under .clicktest-explore in the checkout for "local".
resolve_explore_remote_dir() {
  local target="$1" explore_id="$2" repo_dir="$3"
  if [[ "$target" == "local" ]]; then
    echo "$repo_dir/$EXPLORE_STATE_DIRNAME/$explore_id"
  else
    echo "$EXPLORE_REMOTE_BASE_DIR/$explore_id"
  fi
}

# --- Commands ------------------------------------------------------------
# One per explore script. They need a real Target to run for real. Their
# argument checks are unit-tested in tests/clicktest/explore_cmd_test.sh,
# with run_in_desktop_session and the build faked.

# cmd_explore_app_start TARGET_FLAG DATABASE_FLAG TODAY_FLAG [REPO_DIR]
# "explore-app.sh start": builds the app (over ssh:// it sends the working
# tree first), copies the database so exploring never changes the checked-in
# one, starts the app in the Desktop session and records the session.
cmd_explore_app_start() {
  local target_flag="$1" database_flag="$2" today_flag="$3" repo_dir="${4:-.}"

  local target
  target="$(resolve_target "$target_flag")" || exit $?
  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi
  if [[ -z "$EXPLORE_SLN_NAME" || -z "$EXPLORE_EXE_RELATIVE_PATH" ]]; then
    echo "clicktest.config must name CLICKTEST_SOLUTION and CLICKTEST_APP_EXE (or set them in the environment)." >&2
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
# "explore-app.sh stop": ends the recorded process, then removes the working
# directory and the state file. taskkill needs no Desktop session.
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
# "explore-screenshot.sh": captures the app's window and copies the PNG to
# OUTPUT_FLAG (default: explore-screenshot.png in REPO_DIR).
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
# "explore-tree.sh": dumps the app's UI Automation tree, copies the text
# file to OUTPUT_FLAG (default: explore-tree.txt in REPO_DIR) and prints it.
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
# "explore-act.sh": clicks, types into or reads the element AUTOMATION_ID.
# Prints "OK" for click and type, or the value read.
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
