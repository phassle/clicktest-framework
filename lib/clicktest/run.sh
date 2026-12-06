#!/usr/bin/env bash
# The `clicktest run` subcommand (Spec issue #40, "The Run command"; tickets
# #43, #45). Both modes are built here: `ssh://` builds the caller's pushed
# commit on the Target through a scheduled task (cmd_run -> _run_ssh_mode);
# `local` builds and tests the caller's own checkout in place, with no
# scheduled task, no fetch and no copy-back (cmd_run -> _run_local_mode). The
# lock/queue across several agents on one Target (ticket #50) is out of
# scope for ssh:// mode; this file keeps every run's own naming unique (the
# run id) so that seam stays clean.
#
# Requires common.sh (validate_address, resolve_target, ssh_exec,
# ssh_exec_script, ssh_write_remote_file, ssh_send_archive,
# scp_fetch_evidence) and check.sh (run_probe, parse_readiness_report) to
# already be sourced, and CLICKTEST_LIB_DIR to point at this directory. The
# functions that touch ssh, scp, schtasks or a Target's filesystem (ssh://
# mode) or dotnet and a Desktop session (local mode) are exercised against a
# real Target or a real Windows machine by hand (no dependency-free unit
# test can stand in for one); see tests/clicktest/run_test.sh for the pure
# helpers this file also defines, and tests/clicktest/run_cmd_test.sh /
# run_local_cmd_test.sh for cmd_run's own branching with those functions
# faked out, both unit-tested directly.
#
# ssh:// mode's queue/lock across several agents on one Target (ticket #50)
# lives in lock.sh, sourced after this file (it reuses RUN_REMOTE_BASE_DIR,
# task_name_for_run, shot_task_name_for_run and remote_read_file, all defined
# below). local mode never calls anything in lock.sh: _run_local_mode's own
# body is the proof that it takes no lock.

readonly RUN_DEFAULT_TIMEOUT_SECONDS=600
readonly RUN_POLL_INTERVAL_SECONDS=3
readonly RUN_SHOT_WAIT_SECONDS=30
readonly RUN_REMOTE_BASE_DIR='C:/clicktest/runs'
# Ticket #50: the build step's own timeout. Before this ticket, a stuck
# `dotnet restore`/`dotnet build` on the Target could hang a run forever --
# unlike the test step, the build step had no timeout at all (found live
# while proving the queue/lock; see docs/known-limitations.md and
# docs/adr/0007-queue-lock-and-isolation.md). run_build.ps1 is given the same
# budget as the run's own --timeout, kills the build's process tree if it
# runs over, and signals that two ways: the sentinel exit code below (chosen
# so it can never collide with a real dotnet/MSBuild exit code) and a marker
# line in its output. build_timed_out (below) checks both.
readonly RUN_BUILD_TIMEOUT_EXIT_CODE=124
readonly RUN_BUILD_TIMEOUT_MARKER='CLICKTEST_BUILD_TIMED_OUT'
# Spec #77: another app's Click tests run through the same Run command.
# CLICKTEST_SOLUTION (what the build step restores and builds: a .sln or a
# single .csproj), CLICKTEST_PROJECT and CLICKTEST_FILTER override these
# three; unset, the front desk app's are the default.
readonly RUN_SLN_NAME="${CLICKTEST_SOLUTION:-FrontDesk.sln}"
readonly RUN_TEST_FILTER="${CLICKTEST_FILTER:-FullyQualifiedName~FrontDesk.ClickTests}"
# The test step runs this one project directly, not RUN_SLN_NAME (ticket 47,
# found live): a solution-level `dotnet test` runs every test project in the
# solution as its own sequential vstest invocation, and every one of them
# writes to the *same* --logger trx filename in the same --results-directory,
# so only the last invocation's results survive -- silently, since 0
# executed/0 failed still exits 0. Naming this one project directly makes
# that a non-issue: there is only ever one vstest invocation, one TRX. The
# build step still restores/builds RUN_SLN_NAME, since this project's
# ProjectReference to FrontDesk needs the solution-wide restore.
readonly RUN_CLICKTESTS_PROJECT="${CLICKTEST_PROJECT:-tests/FrontDesk.ClickTests/FrontDesk.ClickTests.csproj}"

# generate_run_id COMMIT_SHORT_SHA [TIMESTAMP] [RANDOM_SUFFIX]
# The run id (Spec, "The Run command": "the UTC start time, the short commit
# hash and four random characters"). TIMESTAMP and RANDOM_SUFFIX are
# injectable so tests get a deterministic id; cmd_run calls this with only
# COMMIT_SHORT_SHA, so both default to the real clock and real randomness.
generate_run_id() {
  local commit_short_sha="$1"
  local timestamp="${2:-$(date -u +%Y%m%dT%H%M%SZ)}"
  local random_suffix="${3:-$(run_id_random_suffix)}"
  echo "${timestamp}-${commit_short_sha}-${random_suffix}"
}

# run_id_random_suffix: four lowercase base36 characters ([a-z0-9]), enough
# to keep two runs started in the same second apart.
run_id_random_suffix() {
  LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom 2>/dev/null | head -c 4
}

# validate_timeout_seconds VALUE
# VALUE (the --timeout flag) must be a positive whole number of seconds.
validate_timeout_seconds() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# git_tree_is_dirty REPO_DIR
# True when REPO_DIR's working tree has uncommitted changes, tracked or
# untracked. The Spec requires this to stop a run before it touches the
# Target, so that Evidence always belongs to a known commit.
git_tree_is_dirty() {
  local repo_dir="$1"
  [[ -n "$(git -C "$repo_dir" status --porcelain 2>/dev/null)" ]]
}

# resolve_commit_short REPO_DIR
# The short commit hash for the run id (ticket #45: local mode still needs
# one, but must not fail the whole run just because REPO_DIR has no git
# history -- local mode tests the checkout as it is, uncommitted changes and
# all). Falls back to "nogit" rather than erroring.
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
# True when COMMIT is reachable from some branch on the "origin" remote --
# i.e. it has been pushed, to any branch, not necessarily one named after the
# caller's local branch.
git_commit_is_pushed() {
  local commit="$1" repo_dir="$2"
  git -C "$repo_dir" branch -r --contains "$commit" 2>/dev/null | grep -q 'origin/'
}

# task_name_for_run RUN_ID / shot_task_name_for_run RUN_ID
# The per-run scheduled task names (Spec: "created on every run under a
# unique name"). Namespaced under "clicktest-" so they are easy to recognise
# and clean up by hand if a run is ever interrupted before its own cleanup
# runs.
task_name_for_run() {
  echo "clicktest-$1"
}

shot_task_name_for_run() {
  echo "clicktest-$1-shot"
}

# schtasks_create_command TASK_NAME SCRIPT_PATH
# The schtasks command line that creates a per-run task: "run only when the
# user is logged on" (the InteractiveToken logon type, decided in ticket
# #26), triggered on demand (a later `schtasks /run`, not the /st time)
# rather than waiting for a schedule, and at the caller's own privilege level
# -- no /RL and no /RU, so the task runs unelevated, as the Spec requires.
schtasks_create_command() {
  local task_name="$1" script_path="$2"
  printf 'schtasks /create /tn %s /tr "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File %s" /sc once /st 23:59 /it /f' \
    "$task_name" "$script_path"
}

# render_template_text CONTENT TOKEN=VALUE [TOKEN=VALUE ...]
# The substitution render_template does, given CONTENT directly instead of
# a file to read first -- the part render_template and explore.sh's
# render_explore_script (which needs to combine two files' content before
# substituting) both need. Prints the rendered text and returns success, or
# returns failure (printing nothing) when a {{...}} placeholder is left
# unresolved; the caller names the file in its own error message, since this
# function never read one.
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
# Reads FILE and replaces every {{TOKEN}} with its VALUE. Fails loudly if a
# placeholder is left unresolved, rather than sending a half-filled template
# to the Target.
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
# True when the Target-side build step (run_build.ps1) hit its own timeout
# and killed the build's process tree, rather than merely failing to build
# (ticket #50). Checked two ways -- the sentinel exit code run_build.ps1
# uses on a timeout and the marker line it also prints -- so a layer between
# here and the Target that changed one signal without the other still gets
# caught.
build_timed_out() {
  local build_status="$1" build_output="$2"
  [[ "$build_status" -eq "$RUN_BUILD_TIMEOUT_EXIT_CODE" || "$build_output" == *"$RUN_BUILD_TIMEOUT_MARKER"* ]]
}

# remote_path_exists TARGET PATH
# True when PATH exists on TARGET. Used to poll for the exit-code file and
# the screenshot's done marker, both written by a scheduled task running
# inside the Desktop session.
remote_path_exists() {
  local target="$1" path="$2"
  local answer
  answer="$(ssh_exec "$target" "if (Test-Path '$path') { 'yes' } else { 'no' }" 2>/dev/null | tr -d '\r\n')"
  [[ "$answer" == "yes" ]]
}

# remote_read_file TARGET PATH
# Reads a small text file from the Target (e.g. the exit-code file or the
# pid file), stripping the CRLF a Windows Target ends its lines with.
remote_read_file() {
  local target="$1" path="$2"
  ssh_exec "$target" "Get-Content -LiteralPath '$path'" 2>/dev/null | tr -d '\r\n'
}

# cleanup_run_remote_side TARGET REMOTE_DIR [TASK_NAME] [SHOT_TASK_NAME]
# Best-effort cleanup: ends and deletes the per-run scheduled task(s) and
# removes the per-run folder. Never fails the caller's own exit code --
# "clean up your scheduled tasks, processes and folders" is a courtesy to
# other agents sharing the Target, not a condition of the run's own result.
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
# The common last step of every ssh:// and local mode exit path once
# EVIDENCE_DIR exists (exit 5's precondition failures -- a malformed
# address, a dirty tree, an unpushed commit -- exit before EVIDENCE_DIR is
# created, so they call this at all, and print no Evidence line, which is
# unchanged by this helper existing). Writes EXIT_CODE into
# EVIDENCE_DIR/exit-code, so a later reader of just that folder knows how
# the run ended without re-parsing stdout/stderr, then prints the
# "Evidence: evidence/<run-id>" line every caller is told to watch for, then
# exits. Each call site still prints its own message (if any) to stderr (or
# tees it into evidence/<run-id>/not-ready.txt) beforehand; this only ends
# the run.
#
# WRITE_EXIT_CODE_FILE defaults to "true". Three exit-3 paths pass "false":
# sending the commit to the Target failing, the Readiness probe itself
# failing, and the Target reporting not-ready. None of them wrote
# evidence/exit-code before this helper existed either -- carried over
# as-is rather than quietly starting to, since this ticket's only job is to
# deduplicate the existing block, not change what it does. The timeout path
# also passes "false": _run_handle_timeout already wrote the file itself,
# before this is called.
finish_run() {
  local code="$1" evidence_dir="$2" run_id="$3" write_exit_code_file="${4:-true}"
  if [[ "$write_exit_code_file" == "true" ]]; then
    echo "exit-code: $code" > "$evidence_dir/exit-code"
  fi
  echo "Evidence: evidence/$run_id"
  exit "$code"
}

# cmd_run TARGET_FLAG TIMEOUT_FLAG WAIT_FLAG [REPO_DIR]
# Implements `clicktest run`. REPO_DIR defaults to the current directory;
# tests that exercise the preconditions override it with a throwaway repo.
# WAIT_FLAG (--wait, minutes) only matters in ssh:// mode: it overrides how
# long a run waits for a busy Target before giving up with exit 6 (ticket
# #50). local mode takes no lock, so it never consults WAIT_FLAG at all.
cmd_run() {
  local target_flag="$1" timeout_flag="$2" wait_flag="$3" repo_dir="${4:-.}"

  local target
  target="$(resolve_target "$target_flag")" || exit $?

  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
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
    # Ticket #45: local mode tests the caller's checkout as it is, uncommitted
    # changes included (Spec, "The two modes"), so the dirty-tree/unpushed-
    # commit preconditions below are ssh:// mode's alone and do not apply.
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
# The ssh:// mode body of cmd_run, split out so cmd_run's preconditions (and
# its exit-5 paths, which never touch the Target) stay easy to read above.
#
# Ticket #50 reordered this from how tickets #43/#45 left it: fetching and
# building happen first, with no lock held, so they can overlap another
# run's test step (ticket #33's decision; measured against the real Target
# -- see docs/adr/0007-queue-lock-and-isolation.md for what overlapping a
# build with another run's Click test showed). The lock is acquired only for
# the test step, and the Readiness check runs *after* the lock is taken
# (Spec acceptance criterion: "a check never judges a desktop that another
# run is using").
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
  # The EXIT trap below reads plain (non-local) _RUN_EXIT_* variables, which
  # _run_exit_cleanup (defined further down) uses, rather than reading
  # "$target"/"$run_id"/etc. as local variables directly from the trap
  # string. Measured difference between bash versions while building this
  # ticket: a trap string that names a *local* variable can find it merely
  # unset on one bash (silently skipping the safety-net release, since
  # `set -u` turns that into an error inside the trap) while the same trap
  # finds it still bound on another -- see docs/adr/0007-queue-lock-and-
  # isolation.md. Plain variables read the same way on every bash tested.
  # release_lock itself is a safety net here: the normal/timeout paths below
  # also release the lock explicitly, right after the test step ends, so a
  # waiting run is not held up by evidence copy-back; the trap calling it
  # again afterward on a lock this run no longer holds is a harmless no-op
  # (lock_release.ps1 only removes a lock that is still RUN_ID's own).
  _RUN_EXIT_TARGET="$target"
  _RUN_EXIT_RUN_ID="$run_id"
  _RUN_EXIT_REMOTE_DIR="$remote_dir"
  _RUN_EXIT_TASK_NAME=""
  _RUN_EXIT_SHOT_TASK_NAME=""
  trap '_run_exit_cleanup' EXIT

  # --- Per-run folder cleanup (ticket #50): spare whoever currently holds
  # the lock (if anyone), delete every other folder older than 24 hours.
  # Runs before the fetch, needs no lock of its own, and never fails the run.
  local spare_ids="$run_id"
  local existing_lock
  existing_lock="$(lock_read "$target" 2>/dev/null)" || existing_lock=""
  if parse_lock_record "$existing_lock"; then
    spare_ids="$spare_ids,$LOCK_RUN_ID"
  fi

  ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$remote_dir' | Out-Null" >/dev/null
  run_cleanup_old_folders "$target" "$spare_ids" >/dev/null 2>&1 || true

  # --- Fetch the caller's commit onto the Target (outside the lock). The
  # Spec's default is to forward the caller's SSH agent so the Target can
  # `git fetch`; this was tested and does not work in the environment this
  # ticket was built in (no running ssh-agent, and this Mac's default key is
  # not accepted by GitHub), so the Spec's named fallback is used
  # unconditionally instead: send the commit with `git archive` over SSH.
  # See docs/adr/0003-run-over-ssh.md.
  if ! (git -C "$repo_dir" archive --format=tar "$commit" | ssh_send_archive "$target" "$remote_dir"); then
    echo "Could not send commit $commit_short to the Target at '$target'." | tee "$evidence_dir/not-ready.txt" >&2
    finish_run 3 "$evidence_dir" "$run_id" false
  fi

  # --- Build. No Desktop session is needed for this, so it runs as a plain
  # SSH command, not a scheduled task. Given the same budget as the run's own
  # --timeout (ticket #50: the build used to have no timeout of its own at
  # all -- see build_timed_out's own comment and docs/adr/0007-queue-lock-
  # and-isolation.md).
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

  # --- Lock (ticket #50): acquired just before the test step, held only for
  # it. Waits out another run's hold (printing who holds it, per the Spec),
  # takes over a stale one, or gives up after WAIT_SECONDS with exit 6.
  local lock_status=0
  acquire_lock "$target" "$run_id" "$caller" "$timeout_seconds" "$wait_seconds" || lock_status=$?
  if [[ "$lock_status" -eq 6 ]]; then
    finish_run 6 "$evidence_dir" "$run_id"
  elif [[ "$lock_status" -ne 0 ]]; then
    finish_run 3 "$evidence_dir" "$run_id"
  fi

  # --- Readiness check, now that the lock is held (Spec acceptance
  # criterion: "the Readiness check runs after the lock is taken, so a check
  # never judges a desktop that another run is using"), naming the restore
  # command when the Desktop session is specifically disconnected. Exiting
  # here fires the EXIT trap immediately (there is no evidence copy-back in
  # between, unlike the test-step paths further down), which releases the
  # lock: a Target that is not ready should not stay blocked for another run
  # that might find it ready.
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
  # goes through a scheduled task (Spec: "Only the test step goes through the
  # task"). A small wrapper writes the test output to a log and the exit
  # code to a file; the Run command waits for that file.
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
    # The test step has ended (killed and the task ended, above), so the
    # lock is released now rather than waiting for evidence copy-back. The
    # EXIT trap calls release_lock again at process exit regardless -- a
    # harmless no-op repeat once this run no longer owns the lock.
    release_lock "$target" "$run_id" >/dev/null 2>&1 || true
    finish_run 4 "$evidence_dir" "$run_id" false
  fi

  # --- Completed within the timeout: release the lock immediately (the test
  # step has ended), then collect Evidence and map the wrapper's own exit
  # code (0 = every Click test passed, else 1). Evidence copy-back needs no
  # Desktop session, so it is deliberately left outside the lock, the same
  # way fetching and building are (ticket #33's decision). The EXIT trap
  # calls release_lock again at process exit regardless -- a harmless no-op
  # repeat once this run no longer owns the lock.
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
# The EXIT trap's own body (ticket #50). Reads the plain (non-local)
# _RUN_EXIT_* variables _run_ssh_mode mirrors its own locals into, rather
# than the trap string reading those locals directly -- see _run_ssh_mode's
# own comment, by its `trap` line, for why. Runs once per process exit, for
# every ssh:// mode exit path (including the exit-5/2/3 paths that run
# before the lock is ever acquired, where release_lock's own no-op-if-not-
# owner check makes this a harmless call).
_run_exit_cleanup() {
  release_lock "$_RUN_EXIT_TARGET" "$_RUN_EXIT_RUN_ID" >/dev/null 2>&1 || true
  cleanup_run_remote_side "$_RUN_EXIT_TARGET" "$_RUN_EXIT_REMOTE_DIR" "$_RUN_EXIT_TASK_NAME" "$_RUN_EXIT_SHOT_TASK_NAME"
}

# _run_handle_timeout TARGET REMOTE_DIR RUN_ID EVIDENCE_DIR TIMEOUT_SECONDS
#                      TASK_NAME PID_FILE OUTPUT_LOG
# On a timeout (Spec: "the run takes a screenshot of the desktop, ends the
# task and its processes, and exits with 4"): the screenshot is taken by its
# own short-lived scheduled task, because only a task running inside the
# Desktop session can see the screen -- the SSH session polling for the
# exit-code file cannot.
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

  # Kill the process tree *before* ending the task, not after: `schtasks
  # /end` kills only the task's own directly-launched process (the
  # PowerShell host running run_wrapper.ps1), not its dotnet/testhost
  # descendants. Ending the task first was tried and measured live (ticket
  # #43): it let `taskkill /PID <pid> /T /F` run against an already-dead
  # parent, which silently failed to reach the grandchildren, so a hung
  # dotnet/testhost pair outlived the "killed" run until its own sleep
  # happened to finish minutes later. Killing the still-live tree first,
  # then ending/deleting the task, does not have that race.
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
# Copies a completed run's Evidence back into the caller's checkout, flat
# (screenshots and the TRX report directly under evidence/<run-id>/, not
# nested under an extra nested-remote-path directory of their own).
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

# --- local mode (ticket #45) ---------------------------------------------
# The caller is already in a Desktop session (a developer's own Windows PC,
# or the hosted runner's own interactive desktop -- see docs/known-
# limitations.md), so none of ssh:// mode's machinery applies: no probe, no
# scheduled task, no fetch and no copy-back. Evidence is written straight
# into the caller's own evidence/<run-id>/. Ticket #50: the caller already
# owns the machine outright, so _run_local_mode below never calls anything
# in lock.sh -- that is itself the proof that local mode takes no lock.

# _run_local_mode TIMEOUT_SECONDS REPO_DIR
# The local-mode body of cmd_run.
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
# Restores and builds SLN_NAME in REPO_DIR directly (no ssh: the caller is
# the Target). Prints the combined build output and returns its exit status.
# The one place local mode's build step touches `dotnet`; overridden by a
# fake in tests, the same way run_probe is for ssh:// mode's readiness
# precheck. Needs a real .NET SDK to verify for real.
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
# Runs the Click tests directly, with CLICKTEST_EVIDENCE_DIR set so the test
# project writes its screenshots and tree dumps straight into EVIDENCE_DIR
# (the same flat layout ssh:// mode collects into). Writes combined
# stdout/stderr to OUTPUT_LOG. Enforces TIMEOUT_SECONDS itself -- unlike
# ssh:// mode, there is no remote exit-code file to poll for -- and returns
# 124 (the same convention GNU coreutils' timeout(1) uses) if it is
# exceeded, after killing the test process tree and capturing a desktop
# screenshot the same way ssh:// mode's timeout path does (reusing
# run_screenshot.ps1 through ssh_exec_script's own "local" branch).
#
# PROJECT_PATH names the Click test project directly (RUN_CLICKTESTS_PROJECT),
# not the whole solution -- ticket 47, found live: a solution-level
# `dotnet test <sln>` runs every test project in the solution as its own
# vstest invocation, one after another, each one writing to the *same*
# --logger trx filename in the same --results-directory, so only the *last*
# project's results survive; `dotnet test` still exits 0 when this happens,
# since "0 executed, 0 failed" reads as a pass. Naming one project directly
# means there is only ever one vstest invocation here, so this race cannot
# happen. See docs/known-limitations.md and docs/adr/0008-pr-comment-per-scenario.md.
#
# --results-directory is deliberately a throwaway directory, not
# EVIDENCE_DIR itself: confirmed live on the hosted runner while building
# this ticket, vstest *relocates* any file a test attaches with
# TestContext.AddTestAttachment (the Click test's screenshot and UI tree
# dump) into its own nested attachment folder under --results-directory --
# not a copy, a move, and it does this regardless of where the file was
# originally written. Pointing --results-directory straight at EVIDENCE_DIR
# nests the screenshot under an extra attachment-folder path instead of
# leaving it flat; pointing it somewhere else entirely and only copying the
# lone *.trx file back, as a first attempt here did, is worse -- it silently
# discards the screenshot along with the rest of that throwaway directory.
# _run_local_collect_trx below moves *everything* vstest wrote back up into
# EVIDENCE_DIR, nested attachment folder and all, so nothing is lost even
# though the exact path is not perfectly flat.
#
# The one place local mode's test step touches `dotnet` and the Desktop
# session; overridden by a fake in tests. Needs a real Windows Desktop
# session to verify for real.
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
# Moves everything vstest wrote into its own throwaway results directory
# (the .trx report, and any TestContext.AddTestAttachment file vstest chose
# to relocate there -- see run_local_test's own comment) up into
# EVIDENCE_DIR, so nothing it collected is lost even when vstest nests an
# attachment under its own extra folder rather than leaving it flat.
_run_local_collect_trx() {
  local trx_dir="$1" evidence_dir="$2"
  [[ -d "$trx_dir" ]] || return 0
  find "$trx_dir" -mindepth 1 -maxdepth 1 -exec mv {} "$evidence_dir/" \; 2>/dev/null || true
}

# _run_local_kill_test_tree PID
# Ends PID and its descendants (dotnet spawns its own testhost process,
# which a plain `kill` on the bash job's pid would not reach) -- the same
# "kill the still-live tree first" lesson ssh:// mode's ADR records for its
# own timeout path. `taskkill` is Windows-only, which is fine: local mode
# only ever runs on a Windows machine (Spec: "local mode must work on a
# Windows machine").
_run_local_kill_test_tree() {
  local pid="$1"
  taskkill //PID "$pid" //T //F >/dev/null 2>&1 || true
}
