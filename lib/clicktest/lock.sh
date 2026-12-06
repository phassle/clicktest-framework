#!/usr/bin/env bash
# The queue/lock across several agents on one Target (Spec issue #40,
# "Several agents on one Target"; decided in ticket #33; built in ticket
# #50). Only `ssh://` mode takes this lock -- `local` mode's caller already
# owns the machine, so _run_local_mode in run.sh never calls anything here.
#
# The lock covers the test step only (ticket #33's decision): run.sh acquires
# it just before the scheduled task starts and releases it as soon as that
# task has ended, so fetching and building (outside the lock) can overlap
# another run's test step -- see docs/adr/0007-queue-lock-and-isolation.md
# for what measuring that overlap against the real Target showed.
#
# Requires common.sh (ssh_exec, ssh_exec_script) and run.sh (RUN_REMOTE_BASE_DIR,
# task_name_for_run, shot_task_name_for_run, remote_read_file, render_template)
# to already be sourced, and CLICKTEST_LIB_DIR to point at this directory.
# lock_try_acquire, lock_read, release_lock, lock_force_release and
# lock_end_stale_run are the functions that touch ssh/the Target's filesystem
# and scheduled tasks; every test below fakes exactly those out, the same way
# run_cmd_test.sh fakes run_probe -- no network and no Target. See
# tests/clicktest/lock_test.sh for the pure helpers this file also defines,
# and tests/clicktest/lock_cmd_test.sh for acquire_lock's own waiting/
# stale-takeover logic with the Target-touching functions faked.

# The lock file's fixed location, outside every per-run folder under
# RUN_REMOTE_BASE_DIR (ticket #33: "one lock file ... in a fixed place
# outside every per-run folder").
readonly LOCK_PATH='C:/clicktest/lock.txt'

# A waiting run polls every 5 seconds (ticket #33's decision) and reports the
# holder every 30 seconds (Spec acceptance criterion). The default wait
# budget is 15 minutes; `--wait <minutes>` overrides it (clicktest's own CLI
# parsing). A lock is stale once it is older than its own recorded timeout
# plus this many seconds (ticket #33: "the timeout recorded in it plus 2
# minutes").
readonly LOCK_POLL_INTERVAL_SECONDS=5
readonly LOCK_REPORT_INTERVAL_SECONDS=30
readonly LOCK_DEFAULT_WAIT_MINUTES=15
readonly LOCK_STALE_GRACE_SECONDS=120

# validate_wait_minutes VALUE
# VALUE (the --wait flag) must be a positive whole number of minutes, the
# same shape validate_timeout_seconds enforces for --timeout.
validate_wait_minutes() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# caller_identity
# "user@host" for the machine invoking clicktest run -- recorded in the lock
# so a waiting run and clicktest restore can both name who holds the Target
# (ticket #33: "it records ... who started the run (user and host of the
# caller)").
caller_identity() {
  local user host
  user="$(id -un 2>/dev/null || whoami)"
  host="$(hostname -s 2>/dev/null || hostname)"
  echo "${user}@${host}"
}

# format_epoch_utc EPOCH_SECONDS
# Renders EPOCH_SECONDS as an ISO-8601 UTC timestamp, for messages only (the
# lock itself stores the raw epoch -- see format_lock_record). GNU date (the
# CI runner, and a Linux Target) and BSD date (this ticket's own Mac) spell
# "parse this epoch" differently, so this tries both and uses whichever the
# local `date` understands.
format_epoch_utc() {
  local epoch="$1"
  date -u -d "@$epoch" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null \
    || date -u -r "$epoch" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null
}

# format_lock_record RUN_ID CALLER START_EPOCH TIMEOUT_SECONDS
# The lock file's content: plain "KEY=value" lines, the same convention
# judge.ps1's Format-ReadinessReport uses, so no JSON parser is needed on
# either side. START_EPOCH is the caller's own wall clock at the moment the
# lock was acquired (UTC seconds since the epoch); TIMEOUT_SECONDS is the
# run's own --timeout, since that bounds how long the test step the lock
# covers can legitimately run.
format_lock_record() {
  local run_id="$1" caller="$2" start_epoch="$3" timeout_seconds="$4"
  printf 'RUN_ID=%s\nCALLER=%s\nSTART_EPOCH=%s\nTIMEOUT_SECONDS=%s' \
    "$run_id" "$caller" "$start_epoch" "$timeout_seconds"
}

# parse_lock_record TEXT
# Parses format_lock_record's own shape into the globals LOCK_RUN_ID,
# LOCK_CALLER, LOCK_START_EPOCH and LOCK_TIMEOUT_SECONDS. Returns failure when
# TEXT is empty, "LOCK_ABSENT" (lock_read's own marker for "no lock file") or
# otherwise carries no RUN_ID= line -- the same "no verdict" contract
# parse_readiness_report uses for check.sh.
parse_lock_record() {
  local text="$1"
  LOCK_RUN_ID=""
  LOCK_CALLER=""
  LOCK_START_EPOCH=""
  LOCK_TIMEOUT_SECONDS=""
  if [[ -z "$text" || "$text" == "LOCK_ABSENT"* ]]; then
    return 1
  fi
  local line
  while IFS= read -r line; do
    line="${line%$'\r'}" # a Windows Target ends its lines with CRLF
    case "$line" in
      RUN_ID=*) LOCK_RUN_ID="${line#RUN_ID=}" ;;
      CALLER=*) LOCK_CALLER="${line#CALLER=}" ;;
      START_EPOCH=*) LOCK_START_EPOCH="${line#START_EPOCH=}" ;;
      TIMEOUT_SECONDS=*) LOCK_TIMEOUT_SECONDS="${line#TIMEOUT_SECONDS=}" ;;
    esac
  done <<< "$text"
  [[ -n "$LOCK_RUN_ID" ]]
}

# lock_is_stale START_EPOCH TIMEOUT_SECONDS NOW_EPOCH
# True once NOW_EPOCH is more than TIMEOUT_SECONDS plus the 2-minute grace
# period past START_EPOCH (ticket #33: "a lock is stale when it is older than
# the timeout recorded in it plus 2 minutes; no live run can hold it that
# long, because the Run command ends its own test step at the timeout").
lock_is_stale() {
  local start_epoch="$1" timeout_seconds="$2" now_epoch="$3"
  (( now_epoch - start_epoch > timeout_seconds + LOCK_STALE_GRACE_SECONDS ))
}

# --- Target-touching primitives -----------------------------------------
# lock_try_acquire, lock_read, release_lock, lock_force_release and
# lock_end_stale_run are the only functions here that touch ssh or the
# Target's filesystem/scheduled tasks. Every one of them is faked out in
# tests/clicktest/lock_cmd_test.sh, the same way run_probe is faked for
# cmd_check/cmd_run. NEEDS A TARGET TO VERIFY FOR REAL.

# lock_try_acquire TARGET CONTENT
# Attempts to atomically create the lock file with CONTENT (lib/clicktest/
# lock_acquire.ps1: [System.IO.File]::Open(..., CreateNew, ...) -- the same
# "fails if it already exists" guarantee a POSIX open(O_CREAT|O_EXCL) gives,
# so two runs racing for the lock cannot both create it). Prints
# "LOCK_RESULT=acquired" on success, or "LOCK_RESULT=held" followed by the
# existing lock's own content when another run already holds it, or
# "LOCK_RESULT=error ..." when the attempt itself could not be made (e.g. the
# Target is unreachable).
lock_try_acquire() {
  local target="$1" content="$2"
  local script
  script="$(render_template "$CLICKTEST_LIB_DIR/lock_acquire.ps1" "LOCK_PATH=$LOCK_PATH" "CONTENT=$content")"
  ssh_exec_script "$target" "$script"
}

# lock_read TARGET
# Prints the lock file's content, or the literal "LOCK_ABSENT" when no lock
# is held. Used by clicktest restore's refusal check and by run.sh's own
# per-run folder cleanup (to spare the current holder's folder).
lock_read() {
  local target="$1"
  ssh_exec "$target" "if (Test-Path -LiteralPath '$LOCK_PATH') { Get-Content -LiteralPath '$LOCK_PATH' } else { Write-Output 'LOCK_ABSENT' }" 2>/dev/null
}

# release_lock TARGET RUN_ID
# Removes the lock file, but only when it is still RUN_ID's own lock
# (lib/clicktest/lock_release.ps1 checks the RUN_ID= line before deleting) --
# a defensive check, not load-bearing in the common case, since by the time a
# run releases its own lock no one else should have been able to acquire it.
# Called once a run's test step has ended (promptly, so the next waiting run
# is not held up by evidence copy-back -- see run.sh's _run_ssh_mode) and
# again, harmlessly, from run.sh's EXIT trap as a safety net.
release_lock() {
  local target="$1" run_id="$2"
  local script
  script="$(render_template "$CLICKTEST_LIB_DIR/lock_release.ps1" "LOCK_PATH=$LOCK_PATH" "RUN_ID=$run_id")"
  ssh_exec_script "$target" "$script"
}

# lock_force_release TARGET
# Removes the lock file unconditionally, whoever owns it. Used only when
# taking over a stale lock (acquire_lock), right after lock_end_stale_run has
# already ended the stale run's task and processes.
lock_force_release() {
  local target="$1"
  ssh_exec "$target" "Remove-Item -LiteralPath '$LOCK_PATH' -Force -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
}

# lock_end_stale_run TARGET STALE_RUN_ID
# Ends the stale run's task and processes (ticket #33: "the run that finds a
# stale lock takes over: it ends the scheduled task and the processes of the
# stale run, deletes that task"). Kills the still-live process tree before
# ending the task, the same order run.sh's own timeout handling uses and
# docs/adr/0003-run-over-ssh.md explains (schtasks /end alone does not reach
# the dotnet/testhost descendants). Reuses run.sh's own naming helpers and
# RUN_REMOTE_BASE_DIR, so run.sh must be sourced before this file.
lock_end_stale_run() {
  local target="$1" stale_run_id="$2"
  local stale_pid_file="$RUN_REMOTE_BASE_DIR/$stale_run_id/pid.txt"
  local pid
  pid="$(remote_read_file "$target" "$stale_pid_file")"
  if [[ -n "$pid" ]]; then
    ssh_exec "$target" "taskkill /PID $pid /T /F" >/dev/null 2>&1 || true
  fi
  local run_task shot_task
  run_task="$(task_name_for_run "$stale_run_id")"
  shot_task="$(shot_task_name_for_run "$stale_run_id")"
  ssh_exec "$target" "schtasks /end /tn $run_task 2>\$null; schtasks /delete /tn $run_task /f 2>\$null" >/dev/null 2>&1 || true
  ssh_exec "$target" "schtasks /end /tn $shot_task 2>\$null; schtasks /delete /tn $shot_task /f 2>\$null" >/dev/null 2>&1 || true
}

# run_cleanup_old_folders TARGET SPARE_RUN_IDS_CSV
# Deletes per-run folders under RUN_REMOTE_BASE_DIR older than 24 hours,
# except the ones named in SPARE_RUN_IDS_CSV (ticket #33: "folders older than
# 24 hours are deleted at the start of a run, except the lock holder's").
# Best-effort, like cleanup_run_remote_side: a cleanup failure never fails
# the caller's own run.
run_cleanup_old_folders() {
  local target="$1" spare_csv="$2"
  local script
  script="$(render_template "$CLICKTEST_LIB_DIR/run_cleanup.ps1" "RUN_REMOTE_BASE_DIR=$RUN_REMOTE_BASE_DIR" "SPARE_RUN_IDS=$spare_csv")"
  ssh_exec_script "$target" "$script"
}

# --- acquire_lock: the queue ---------------------------------------------

# acquire_lock TARGET RUN_ID CALLER TIMEOUT_SECONDS WAIT_SECONDS
#              [POLL_INTERVAL_SECONDS] [REPORT_INTERVAL_SECONDS]
# Tries to acquire the lock, waiting out another run's hold and taking over a
# stale one, per ticket #33:
#   - A run that finds the lock taken waits and polls every 5 seconds. It
#     prints one line when it starts to wait, naming the holder, and one
#     line every 30 seconds after that.
#   - It gives up after WAIT_SECONDS (returns 6, "the Target is busy").
#   - A stale lock is taken over: the stale run's task and processes are
#     ended, its lock is force-removed, and this run retries immediately.
# POLL_INTERVAL_SECONDS and REPORT_INTERVAL_SECONDS default to the real
# constants above; tests/clicktest/lock_cmd_test.sh overrides both with tiny
# values so the waiting/reporting/giving-up paths can be exercised without a
# real wait. Returns 0 once acquired, 6 once WAIT_SECONDS has elapsed, or 2
# when the Target itself could not be reached to even attempt the lock (the
# caller maps this to exit 3, the same "could not reach the Target" code the
# Readiness check uses).
acquire_lock() {
  local target="$1" run_id="$2" caller="$3" timeout_seconds="$4" wait_seconds="$5"
  local poll_interval_seconds="${6:-$LOCK_POLL_INTERVAL_SECONDS}"
  local report_interval_seconds="${7:-$LOCK_REPORT_INTERVAL_SECONDS}"

  local start_wait_epoch="" last_message_epoch=0

  while true; do
    local now_epoch
    now_epoch="$(date -u +%s)"
    local content
    content="$(format_lock_record "$run_id" "$caller" "$now_epoch" "$timeout_seconds")"

    local result status_line
    result="$(lock_try_acquire "$target" "$content")"
    status_line="$(head -1 <<< "$result")"
    status_line="${status_line%$'\r'}"

    if [[ "$status_line" == "LOCK_RESULT=acquired" ]]; then
      return 0
    fi
    if [[ "$status_line" != "LOCK_RESULT=held" ]]; then
      echo "Could not negotiate the lock on the Target at '$target': $result" >&2
      return 2
    fi

    local existing
    existing="$(tail -n +2 <<< "$result")"
    if ! parse_lock_record "$existing"; then
      # Held a moment ago, gone by the time we read it back (the holder just
      # released it). Retry straight away rather than waiting a full poll
      # interval for a lock that may already be free.
      continue
    fi

    if [[ -z "$start_wait_epoch" ]]; then
      start_wait_epoch="$now_epoch"
      last_message_epoch="$now_epoch"
      echo "Target busy: held by $LOCK_CALLER (run $LOCK_RUN_ID) since $(format_epoch_utc "$LOCK_START_EPOCH"). Waiting..."
    elif (( now_epoch - last_message_epoch >= report_interval_seconds )); then
      last_message_epoch="$now_epoch"
      echo "Still waiting for the Target: held by $LOCK_CALLER (run $LOCK_RUN_ID) since $(format_epoch_utc "$LOCK_START_EPOCH")."
    fi

    if lock_is_stale "$LOCK_START_EPOCH" "$LOCK_TIMEOUT_SECONDS" "$now_epoch"; then
      echo "Lock held by $LOCK_CALLER (run $LOCK_RUN_ID) is stale (older than its ${LOCK_TIMEOUT_SECONDS}s timeout plus 2 minutes). Taking over: ending its task and processes."
      lock_end_stale_run "$target" "$LOCK_RUN_ID"
      lock_force_release "$target"
      continue
    fi

    if (( now_epoch - start_wait_epoch >= wait_seconds )); then
      echo "Gave up waiting for the Target at '$target' after $((wait_seconds / 60)) minute(s); still held by $LOCK_CALLER (run $LOCK_RUN_ID)." >&2
      return 6
    fi

    sleep "$poll_interval_seconds"
  done
}
