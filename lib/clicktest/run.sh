#!/usr/bin/env bash
# The Run command: `clicktest run`. Builds the app and runs the Click tests.
#   ssh://  sends the pushed commit to the Target, builds it there, and runs
#           the Click tests through a scheduled task (cmd_run -> _run_ssh_mode).
#   local   builds and tests the caller's own checkout in place
#           (cmd_run -> _run_local_mode).
#
# Needs common.sh and check.sh sourced first, and CLICKTEST_LIB_DIR pointing
# at this directory. lock.sh is sourced after this file: it holds the lock
# that queues several runs on one Target, used by ssh:// mode only.
#
# Exit codes: 0 passed, 1 a Click test failed, 2 build failed, 3 Target not
# ready or unreachable, 4 timed out, 5 bad arguments or preconditions,
# 6 gave up waiting for a busy Target.

readonly RUN_DEFAULT_TIMEOUT_SECONDS=600
readonly RUN_POLL_INTERVAL_SECONDS=3
readonly RUN_SHOT_WAIT_SECONDS=30
readonly RUN_REMOTE_BASE_DIR='C:/clicktest/runs'
# run_build.ps1 signals a build timeout two ways: this exit code, which no
# real dotnet exit code uses, and this marker line in its output.
readonly RUN_BUILD_TIMEOUT_EXIT_CODE=124
readonly RUN_BUILD_TIMEOUT_MARKER='CLICKTEST_BUILD_TIMED_OUT'
# What to build and test comes from the repo's clicktest.config (or from
# CLICKTEST_CONFIG, a path to another one); an environment variable of the
# same name wins over the file. The test step runs the one Click test
# project, not the solution: a solution-level `dotnet test` runs every test
# project in turn, each writing the same TRX file, so only the last one's
# results survive.
load_clicktest_config "${CLICKTEST_CONFIG:-$CLICKTEST_LIB_DIR/../../clicktest.config}"
readonly RUN_SLN_NAME="${CLICKTEST_SOLUTION:-}"
readonly RUN_TEST_FILTER="${CLICKTEST_FILTER:-}"
readonly RUN_CLICKTESTS_PROJECT="${CLICKTEST_PROJECT:-}"

# generate_run_id COMMIT_SHORT_SHA [TIMESTAMP] [RANDOM_SUFFIX]
# The run id: UTC start time, short commit hash, four random characters.
# The optional arguments let tests get a fixed id.
generate_run_id() {
  local commit_short_sha="$1"
  local timestamp="${2:-$(date -u +%Y%m%dT%H%M%SZ)}"
  local random_suffix="${3:-$(run_id_random_suffix)}"
  echo "${timestamp}-${commit_short_sha}-${random_suffix}"
}

# run_id_random_suffix
# Four characters from [a-z0-9]. Keeps two runs started in the same second apart.
run_id_random_suffix() {
  LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom 2>/dev/null | head -c 4
}

# validate_timeout_seconds VALUE
# True when VALUE is a positive whole number.
validate_timeout_seconds() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# git_tree_is_dirty REPO_DIR
# True when REPO_DIR has uncommitted changes, tracked or untracked.
git_tree_is_dirty() {
  local repo_dir="$1"
  [[ -n "$(git -C "$repo_dir" status --porcelain 2>/dev/null)" ]]
}

# resolve_commit_short REPO_DIR
# The short commit hash for the run id, or "nogit" when REPO_DIR has no git
# history. local mode must not fail for that reason.
resolve_commit_short() {
  local repo_dir="$1"
  local sha
  sha="$(git -C "$repo_dir" rev-parse --short HEAD 2>/dev/null)"
  if [[ -z "$sha" ]]; then
    echo "nogit"
  else
    echo "$sha"
  fi
}

# git_commit_is_pushed COMMIT REPO_DIR
# True when COMMIT is on any branch of the "origin" remote.
git_commit_is_pushed() {
  local commit="$1" repo_dir="$2"
  git -C "$repo_dir" branch -r --contains "$commit" 2>/dev/null | grep -q 'origin/'
}

# task_name_for_run RUN_ID / shot_task_name_for_run RUN_ID
# The scheduled task names of one run. The "clicktest-" prefix makes
# leftovers easy to find and delete by hand.
task_name_for_run() {
  echo "clicktest-$1"
}

shot_task_name_for_run() {
  echo "clicktest-$1-shot"
}

# schtasks_create_command TASK_NAME SCRIPT_PATH
# The schtasks command line that creates a task for SCRIPT_PATH. /it means
# "run only when the user is logged on": only such a task reaches the Desktop
# session. No /RL or /RU, so it runs unelevated. The /st time is never used:
# the task is started with `schtasks /run`.
schtasks_create_command() {
  local task_name="$1" script_path="$2"
  printf 'schtasks /create /tn %s /tr "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File %s" /sc once /st 23:59 /it /f' \
    "$task_name" "$script_path"
}

# render_template_text CONTENT TOKEN=VALUE [TOKEN=VALUE ...]
# Prints CONTENT with every {{TOKEN}} replaced by its VALUE. Fails and prints
# nothing when a {{...}} placeholder is left over.
render_template_text() {
  local content="$1"
  shift
  local pair token value
  for pair in "$@"; do
    token="${pair%%=*}"
    value="${pair#*=}"
    content="${content//\{\{$token\}\}/$value}"
  done
  if [[ "$content" == *'{{'*'}}'* ]]; then
    return 1
  fi
  printf '%s' "$content"
}

# render_template FILE TOKEN=VALUE [TOKEN=VALUE ...]
# render_template_text for the content of FILE. A leftover placeholder is an
# error, so a half-filled script is never sent to the Target.
render_template() {
  local file="$1"
  shift
  local content
  content="$(cat "$file")"
  if ! render_template_text "$content" "$@"; then
    echo "render_template: an unresolved {{...}} placeholder remains in $file" >&2
    return 1
  fi
}

# build_timed_out BUILD_STATUS BUILD_OUTPUT
# True when run_build.ps1 killed the build for running over its time limit,
# as opposed to the build failing. Either signal is enough.
build_timed_out() {
  local build_status="$1" build_output="$2"
  [[ "$build_status" -eq "$RUN_BUILD_TIMEOUT_EXIT_CODE" || "$build_output" == *"$RUN_BUILD_TIMEOUT_MARKER"* ]]
}

# remote_path_exists TARGET PATH
# True when PATH exists on TARGET. Used to poll for files a scheduled task
# writes when it is done.
remote_path_exists() {
  local target="$1" path="$2"
  local answer
  answer="$(ssh_exec "$target" "if (Test-Path '$path') { 'yes' } else { 'no' }" 2>/dev/null | tr -d '\r\n')"
  [[ "$answer" == "yes" ]]
}

# remote_read_file TARGET PATH
# Prints a small text file from the Target, without its CRLF line ending.
remote_read_file() {
  local target="$1" path="$2"
  ssh_exec "$target" "Get-Content -LiteralPath '$path'" 2>/dev/null | tr -d '\r\n'
}

# cleanup_run_remote_side TARGET REMOTE_DIR [TASK_NAME] [SHOT_TASK_NAME]
# Ends and deletes the run's scheduled tasks and removes its folder on the
# Target. Best effort: a failure here never changes the run's exit code.
cleanup_run_remote_side() {
  local target="$1" remote_dir="$2" task_name="${3:-}" shot_task_name="${4:-}"
  if [[ -n "$task_name" ]]; then
    ssh_exec "$target" "schtasks /end /tn $task_name 2>\$null; schtasks /delete /tn $task_name /f 2>\$null" >/dev/null 2>&1 || true
  fi
  if [[ -n "$shot_task_name" ]]; then
    ssh_exec "$target" "schtasks /end /tn $shot_task_name 2>\$null; schtasks /delete /tn $shot_task_name /f 2>\$null" >/dev/null 2>&1 || true
  fi
  if [[ -n "$remote_dir" ]]; then
    ssh_exec "$target" "Remove-Item -Recurse -Force '$remote_dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  fi
}

# finish_run EXIT_CODE EVIDENCE_DIR RUN_ID [WRITE_EXIT_CODE_FILE]
# Ends a run: writes EXIT_CODE to EVIDENCE_DIR/exit-code, prints the
# "Evidence: evidence/<run-id>" line and exits. Pass "false" as the fourth
# argument to skip the exit-code file. The exit-3 paths that write
# not-ready.txt do that, and so does the test timeout path, which has already
# written the file.
finish_run() {
  local code="$1" evidence_dir="$2" run_id="$3" write_exit_code_file="${4:-true}"
  if [[ "$write_exit_code_file" == "true" ]]; then
    echo "exit-code: $code" > "$evidence_dir/exit-code"
  fi
  echo "Evidence: evidence/$run_id"
  exit "$code"
}

# cmd_run TARGET_FLAG TIMEOUT_FLAG WAIT_FLAG [REPO_DIR]
# `clicktest run`. Checks the arguments and preconditions, then hands over to
# the mode's own function. WAIT_FLAG (minutes to wait for a busy Target) only
# applies to ssh:// mode. REPO_DIR defaults to the current directory.
cmd_run() {
  local target_flag="$1" timeout_flag="$2" wait_flag="$3" repo_dir="${4:-.}"

  local target
  target="$(resolve_target "$target_flag")" || exit $?

  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi

  if [[ -z "$RUN_SLN_NAME" || -z "$RUN_CLICKTESTS_PROJECT" || -z "$RUN_TEST_FILTER" ]]; then
    echo "clicktest.config must name CLICKTEST_SOLUTION, CLICKTEST_PROJECT and CLICKTEST_FILTER (or set them in the environment)." >&2
    exit 5
  fi

  local timeout_seconds="$RUN_DEFAULT_TIMEOUT_SECONDS"
  if [[ -n "$timeout_flag" ]]; then
    if ! validate_timeout_seconds "$timeout_flag"; then
      echo "Malformed --timeout: '$timeout_flag'. It must be a positive whole number of seconds." >&2
      exit 5
    fi
    timeout_seconds="$timeout_flag"
  fi

  if [[ "$target" == "local" ]]; then
    # local mode tests the checkout as it is, so the dirty-tree and pushed-
    # commit checks below do not apply.
    _run_local_mode "$timeout_seconds" "$repo_dir"
    return
  fi

  local wait_seconds=$((LOCK_DEFAULT_WAIT_MINUTES * 60))
  if [[ -n "$wait_flag" ]]; then
    if ! validate_wait_minutes "$wait_flag"; then
      echo "Malformed --wait: '$wait_flag'. It must be a positive whole number of minutes." >&2
      exit 5
    fi
    wait_seconds=$((wait_flag * 60))
  fi

  if git_tree_is_dirty "$repo_dir"; then
    echo "The working tree is dirty. 'clicktest run' in ssh:// mode stops before it touches the Target, so that Evidence always belongs to a known commit: commit or stash your changes first." >&2
    exit 5
  fi

  local commit
  commit="$(git -C "$repo_dir" rev-parse HEAD)"
  if ! git_commit_is_pushed "$commit" "$repo_dir"; then
    echo "Commit $commit is not pushed to origin. 'clicktest run' in ssh:// mode tests the pushed commit: push it first." >&2
    exit 5
  fi

  _run_ssh_mode "$target" "$timeout_seconds" "$commit" "$repo_dir" "$wait_seconds"
}

# _run_ssh_mode TARGET TIMEOUT_SECONDS COMMIT REPO_DIR WAIT_SECONDS
# The ssh:// mode run. Sending the commit and building need no Desktop
# session, so they happen without the lock and can overlap another run's
# test step. The lock is held for the Readiness check and the test step only.
# See docs/adr/0007-queue-lock-and-isolation.md.
_run_ssh_mode() {
  local target="$1" timeout_seconds="$2" commit="$3" repo_dir="$4" wait_seconds="$5"

  local commit_short
  commit_short="$(git -C "$repo_dir" rev-parse --short "$commit")"
  local run_id
  run_id="$(generate_run_id "$commit_short")"
  local evidence_dir="$repo_dir/evidence/$run_id"
  mkdir -p "$evidence_dir"

  echo "Run $run_id: target $target, commit $commit_short."

  local caller
  caller="$(caller_identity)"

  local remote_dir="$RUN_REMOTE_BASE_DIR/$run_id"
  local run_task_name="" shot_task_name=""
  # The EXIT trap reads these plain globals, not the locals above: whether a
  # trap can still see a function's locals differs between bash versions.
  # The trap is the safety net. The normal paths release the lock themselves
  # as soon as the test step ends.
  _RUN_EXIT_TARGET="$target"
  _RUN_EXIT_RUN_ID="$run_id"
  _RUN_EXIT_REMOTE_DIR="$remote_dir"
  _RUN_EXIT_TASK_NAME=""
  _RUN_EXIT_SHOT_TASK_NAME=""
  trap '_run_exit_cleanup' EXIT

  # --- Delete run folders older than 24 hours, except this run's and the
  # lock holder's. Never fails the run.
  local spare_ids="$run_id"
  local existing_lock
  existing_lock="$(lock_read "$target" 2>/dev/null)" || existing_lock=""
  if parse_lock_record "$existing_lock"; then
    spare_ids="$spare_ids,$LOCK_RUN_ID"
  fi

  ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$remote_dir' | Out-Null" >/dev/null
  run_cleanup_old_folders "$target" "$spare_ids" >/dev/null 2>&1 || true

  # --- Send the commit to the Target with `git archive` over SSH. The Target
  # then needs no GitHub credentials. See docs/adr/0003-run-over-ssh.md.
  if ! (git -C "$repo_dir" archive --format=tar "$commit" | ssh_send_archive "$target" "$remote_dir"); then
    echo "Could not send commit $commit_short to the Target at '$target'." | tee "$evidence_dir/not-ready.txt" >&2
    finish_run 3 "$evidence_dir" "$run_id" false
  fi

  # --- Build, as a plain SSH command. It gets the same time limit as the
  # test step.
  local build_script
  build_script="$(render_template "$CLICKTEST_LIB_DIR/run_build.ps1" \
    "REMOTE_DIR=$remote_dir" "SLN_NAME=$RUN_SLN_NAME" "BUILD_TIMEOUT_SECONDS=$timeout_seconds" \
    "BUILD_TIMEOUT_EXIT_CODE=$RUN_BUILD_TIMEOUT_EXIT_CODE" "BUILD_TIMEOUT_MARKER=$RUN_BUILD_TIMEOUT_MARKER")"
  local build_output build_status=0
  build_output="$(ssh_exec_script "$target" "$build_script")" || build_status=$?
  printf '%s\n' "$build_output" > "$evidence_dir/build-output.log"
  if build_timed_out "$build_status" "$build_output"; then
    echo "The build did not finish within ${timeout_seconds}s and was killed. See evidence/$run_id/build-output.log." >&2
    finish_run 4 "$evidence_dir" "$run_id"
  elif [[ "$build_status" -ne 0 ]]; then
    echo "Build failed on the Target (exit $build_status). See evidence/$run_id/build-output.log." >&2
    finish_run 2 "$evidence_dir" "$run_id"
  fi

  # --- Take the lock. Waits for a run that holds it, takes over a stale one,
  # or gives up after WAIT_SECONDS with exit 6.
  local lock_status=0
  acquire_lock "$target" "$run_id" "$caller" "$timeout_seconds" "$wait_seconds" || lock_status=$?
  if [[ "$lock_status" -eq 6 ]]; then
    finish_run 6 "$evidence_dir" "$run_id"
  elif [[ "$lock_status" -ne 0 ]]; then
    finish_run 3 "$evidence_dir" "$run_id"
  fi

  # --- Readiness check, after the lock is taken, so it never judges a
  # Desktop session another run is using. A failure here exits, and the EXIT
  # trap releases the lock.
  local report probe_status=0
  report="$(run_probe "$target")" || probe_status=$?
  if ! parse_readiness_report "$report"; then
    {
      echo "Could not reach the Target at '$target' (probe exit $probe_status)."
    } | tee "$evidence_dir/not-ready.txt" >&2
    finish_run 3 "$evidence_dir" "$run_id" false
  fi
  if [[ "$READINESS_READY" != "true" ]]; then
    {
      echo "Target is not ready:"
      local reason
      for reason in ${READINESS_REASONS[@]+"${READINESS_REASONS[@]}"}; do
        echo "  - $reason"
      done
    } | tee "$evidence_dir/not-ready.txt" >&2
    local reason_text="${READINESS_REASONS[*]-}"
    if [[ "$reason_text" == *isconnected* ]]; then
      echo "Restore the Desktop session with: clicktest restore --target $target" | tee -a "$evidence_dir/not-ready.txt" >&2
    fi
    finish_run 3 "$evidence_dir" "$run_id" false
  fi

  # --- Test. Only this step needs the Desktop session, so only this step
  # runs through a scheduled task. The wrapper writes the test output to a
  # log and its exit code to a file, and the loop below waits for that file.
  local evidence_subdir="$remote_dir/evidence"
  local trx_dir="$remote_dir/trx"
  local output_log="$remote_dir/output.log"
  local exitcode_file="$remote_dir/exitcode.txt"
  local pid_file="$remote_dir/pid.txt"
  local wrapper_path="$remote_dir/run_wrapper.ps1"

  local wrapper_script
  wrapper_script="$(render_template "$CLICKTEST_LIB_DIR/run_wrapper.ps1" \
    "PID_FILE=$pid_file" "REMOTE_DIR=$remote_dir" "EVIDENCE_DIR=$evidence_subdir" \
    "PROJECT_PATH=$RUN_CLICKTESTS_PROJECT" "TEST_FILTER=$RUN_TEST_FILTER" "TRX_DIR=$trx_dir" \
    "OUTPUT_LOG=$output_log" "EXITCODE_FILE=$exitcode_file")"
  ssh_write_remote_file "$target" "$wrapper_path" "$wrapper_script" >/dev/null

  run_task_name="$(task_name_for_run "$run_id")"
  _RUN_EXIT_TASK_NAME="$run_task_name"
  ssh_exec "$target" "$(schtasks_create_command "$run_task_name" "$wrapper_path")" >/dev/null
  ssh_exec "$target" "schtasks /run /tn $run_task_name" >/dev/null

  local waited=0 timed_out=0
  while ! remote_path_exists "$target" "$exitcode_file"; do
    if (( waited >= timeout_seconds )); then
      timed_out=1
      break
    fi
    sleep "$RUN_POLL_INTERVAL_SECONDS"
    waited=$((waited + RUN_POLL_INTERVAL_SECONDS))
  done

  if [[ "$timed_out" -eq 1 ]]; then
    _run_handle_timeout "$target" "$remote_dir" "$run_id" "$evidence_dir" "$timeout_seconds" \
      "$run_task_name" "$pid_file" "$output_log"
    shot_task_name="$(shot_task_name_for_run "$run_id")"
    _RUN_EXIT_SHOT_TASK_NAME="$shot_task_name"
    # The test step is over, so release the lock before exiting.
    release_lock "$target" "$run_id" >/dev/null 2>&1 || true
    finish_run 4 "$evidence_dir" "$run_id" false
  fi

  # --- Finished in time. Release the lock first: copying Evidence back needs
  # no Desktop session, and a waiting run should not wait for it.
  local test_exit
  test_exit="$(remote_read_file "$target" "$exitcode_file")"
  release_lock "$target" "$run_id" >/dev/null 2>&1 || true

  _run_collect_evidence "$target" "$evidence_subdir" "$trx_dir" "$output_log" "$evidence_dir"

  if [[ "$test_exit" == "0" ]]; then
    finish_run 0 "$evidence_dir" "$run_id"
  else
    echo "A Click test failed (wrapper exit $test_exit). See evidence/$run_id." >&2
    finish_run 1 "$evidence_dir" "$run_id"
  fi
}

# _run_exit_cleanup
# The EXIT trap of ssh:// mode: releases the lock and cleans up on the
# Target. release_lock does nothing when this run does not hold the lock.
_run_exit_cleanup() {
  release_lock "$_RUN_EXIT_TARGET" "$_RUN_EXIT_RUN_ID" >/dev/null 2>&1 || true
  cleanup_run_remote_side "$_RUN_EXIT_TARGET" "$_RUN_EXIT_REMOTE_DIR" "$_RUN_EXIT_TASK_NAME" "$_RUN_EXIT_SHOT_TASK_NAME"
}

# _run_handle_timeout TARGET REMOTE_DIR RUN_ID EVIDENCE_DIR TIMEOUT_SECONDS
#                      TASK_NAME PID_FILE OUTPUT_LOG
# On a timeout: takes a screenshot of the desktop, kills the test processes,
# ends the task and copies the screenshot and the output log back. The
# screenshot needs its own scheduled task, because an SSH session cannot see
# the Desktop session's screen.
_run_handle_timeout() {
  local target="$1" remote_dir="$2" run_id="$3" evidence_dir="$4" timeout_seconds="$5"
  local task_name="$6" pid_file="$7" output_log="$8"

  local shot_path="$remote_dir/timeout.png"
  local shot_marker="$remote_dir/timeout-done.txt"
  local shot_wrapper_path="$remote_dir/run_screenshot.ps1"
  local shot_script
  shot_script="$(render_template "$CLICKTEST_LIB_DIR/run_screenshot.ps1" \
    "SCREENSHOT_PATH=$shot_path" "DONE_MARKER=$shot_marker")"
  ssh_write_remote_file "$target" "$shot_wrapper_path" "$shot_script" >/dev/null

  local shot_task_name
  shot_task_name="$(shot_task_name_for_run "$run_id")"
  ssh_exec "$target" "$(schtasks_create_command "$shot_task_name" "$shot_wrapper_path")" >/dev/null
  ssh_exec "$target" "schtasks /run /tn $shot_task_name" >/dev/null

  local shot_waited=0
  while ! remote_path_exists "$target" "$shot_marker" && (( shot_waited < RUN_SHOT_WAIT_SECONDS )); do
    sleep 1
    shot_waited=$((shot_waited + 1))
  done

  # Kill the process tree before ending the task. `schtasks /end` kills only
  # the wrapper's PowerShell, and with that parent gone `taskkill /T` no
  # longer finds the dotnet and testhost processes under it.
  local pid
  pid="$(remote_read_file "$target" "$pid_file")"
  if [[ -n "$pid" ]]; then
    ssh_exec "$target" "taskkill /PID $pid /T /F" >/dev/null 2>&1 || true
  fi
  ssh_exec "$target" "schtasks /end /tn $task_name" >/dev/null 2>&1 || true

  scp_fetch_evidence "$target" "$shot_path" "$evidence_dir/timeout.png" >/dev/null 2>&1 || true
  scp_fetch_evidence "$target" "$output_log" "$evidence_dir/output.log" >/dev/null 2>&1 || true

  echo "exit-code: 4" > "$evidence_dir/exit-code"
  echo "Timed out after ${timeout_seconds}s waiting for the Click test on the Target at '$target'." >&2
}

# _run_collect_evidence TARGET REMOTE_EVIDENCE_DIR REMOTE_TRX_DIR
#                        REMOTE_OUTPUT_LOG LOCAL_EVIDENCE_DIR
# Copies a finished run's Evidence, TRX report and output log into
# LOCAL_EVIDENCE_DIR, flat, without the remote folder names.
_run_collect_evidence() {
  local target="$1" remote_evidence_dir="$2" remote_trx_dir="$3" remote_output_log="$4" local_evidence_dir="$5"

  scp_fetch_evidence "$target" "$remote_evidence_dir" "$local_evidence_dir/" >/dev/null 2>&1 || true
  if [[ -d "$local_evidence_dir/evidence" ]]; then
    mv "$local_evidence_dir"/evidence/* "$local_evidence_dir/" 2>/dev/null || true
    rmdir "$local_evidence_dir/evidence" 2>/dev/null || true
  fi

  scp_fetch_evidence "$target" "$remote_trx_dir" "$local_evidence_dir/" >/dev/null 2>&1 || true
  if [[ -d "$local_evidence_dir/trx" ]]; then
    mv "$local_evidence_dir"/trx/* "$local_evidence_dir/" 2>/dev/null || true
    rmdir "$local_evidence_dir/trx" 2>/dev/null || true
  fi

  scp_fetch_evidence "$target" "$remote_output_log" "$local_evidence_dir/output.log" >/dev/null 2>&1 || true
}

# --- local mode ------------------------------------------------------------
# The caller is already in a Desktop session on a Windows machine. So there
# is no Readiness check, no scheduled task, no lock and nothing to copy back:
# Evidence is written straight into evidence/<run-id>/.

# _run_local_mode TIMEOUT_SECONDS REPO_DIR
# The local mode run: build, test, map the result to an exit code.
_run_local_mode() {
  local timeout_seconds="$1" repo_dir="$2"

  local commit_short
  commit_short="$(resolve_commit_short "$repo_dir")"
  local run_id
  run_id="$(generate_run_id "$commit_short")"
  local evidence_dir="$repo_dir/evidence/$run_id"
  mkdir -p "$evidence_dir"

  echo "Run $run_id: target local, commit $commit_short."

  local build_output build_status=0
  build_output="$(run_local_build "$repo_dir" "$RUN_SLN_NAME")" || build_status=$?
  printf '%s\n' "$build_output" > "$evidence_dir/build-output.log"
  if [[ "$build_status" -ne 0 ]]; then
    echo "Build failed (exit $build_status). See evidence/$run_id/build-output.log." >&2
    finish_run 2 "$evidence_dir" "$run_id"
  fi

  local output_log="$evidence_dir/output.log"
  local test_status=0
  run_local_test "$repo_dir" "$RUN_CLICKTESTS_PROJECT" "$RUN_TEST_FILTER" "$evidence_dir" "$output_log" "$timeout_seconds"
  test_status=$?

  if [[ "$test_status" -eq 124 ]]; then
    echo "Timed out after ${timeout_seconds}s waiting for the Click test." >&2
    finish_run 4 "$evidence_dir" "$run_id"
  fi

  if [[ "$test_status" -eq 0 ]]; then
    finish_run 0 "$evidence_dir" "$run_id"
  else
    echo "A Click test failed (exit $test_status). See evidence/$run_id." >&2
    finish_run 1 "$evidence_dir" "$run_id"
  fi
}

# run_local_build REPO_DIR SLN_NAME
# Restores and builds SLN_NAME in REPO_DIR. Prints the build output and
# returns dotnet's exit status. Tests replace this function with a fake.
run_local_build() {
  local repo_dir="$1" sln_name="$2"
  (
    cd "$repo_dir" || exit 125
    dotnet restore "$sln_name" 2>&1
    status=$?
    if [[ "$status" -ne 0 ]]; then
      exit "$status"
    fi
    dotnet build "$sln_name" --configuration Release --no-restore 2>&1
    exit $?
  )
}

# run_local_test REPO_DIR PROJECT_PATH TEST_FILTER EVIDENCE_DIR OUTPUT_LOG TIMEOUT_SECONDS
# Runs the Click tests of one project, with output in OUTPUT_LOG. Returns
# dotnet's exit status, or 124 on a timeout, after killing the test processes
# and taking a screenshot. Tests replace this function with a fake.
#
# --results-directory is a temporary folder, not EVIDENCE_DIR: vstest moves
# every file a test attaches into a nested folder under it. Everything in
# that folder is moved into EVIDENCE_DIR afterwards, so nothing is lost.
run_local_test() {
  local repo_dir="$1" project_path="$2" test_filter="$3" evidence_dir="$4" output_log="$5" timeout_seconds="$6"

  local trx_dir
  trx_dir="$(mktemp -d)"

  (
    cd "$repo_dir" || exit 125
    CLICKTEST_EVIDENCE_DIR="$evidence_dir" dotnet test "$project_path" --configuration Release --no-build \
      --filter "$test_filter" --logger "trx;LogFileName=test-results.trx" \
      --results-directory "$trx_dir" 2>&1
  ) > "$output_log" 2>&1 &
  local test_pid=$!

  local waited=0 timed_out=0
  while kill -0 "$test_pid" 2>/dev/null; do
    if (( waited >= timeout_seconds )); then
      timed_out=1
      break
    fi
    sleep 1
    waited=$((waited + 1))
  done

  local test_status
  if [[ "$timed_out" -eq 1 ]]; then
    _run_local_kill_test_tree "$test_pid"
    wait "$test_pid" 2>/dev/null
    local shot_script
    shot_script="$(render_template "$CLICKTEST_LIB_DIR/run_screenshot.ps1" \
      "SCREENSHOT_PATH=$evidence_dir/timeout.png" "DONE_MARKER=$evidence_dir/timeout-done.txt")"
    ssh_exec_script "local" "$shot_script" >/dev/null 2>&1 || true
    test_status=124
  else
    wait "$test_pid"
    test_status=$?
  fi

  _run_local_collect_trx "$trx_dir" "$evidence_dir"
  rm -rf "$trx_dir"

  return "$test_status"
}

# _run_local_collect_trx TRX_DIR EVIDENCE_DIR
# Moves everything vstest wrote in TRX_DIR (the TRX report and any attached
# files) into EVIDENCE_DIR.
_run_local_collect_trx() {
  local trx_dir="$1" evidence_dir="$2"
  [[ -d "$trx_dir" ]] || return 0
  find "$trx_dir" -mindepth 1 -maxdepth 1 -exec mv {} "$evidence_dir/" \; 2>/dev/null || true
}

# _run_local_kill_test_tree PID
# Kills PID and its child processes. dotnet starts a separate testhost
# process that a plain `kill` would leave running. taskkill is Windows-only,
# and so is local mode.
_run_local_kill_test_tree() {
  local pid="$1"
  taskkill //PID "$pid" //T //F >/dev/null 2>&1 || true
}
