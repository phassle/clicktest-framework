#!/usr/bin/env bash
# The queue for several agents on one Target: a lock file on the Target. Only
# ssh:// mode takes it. In local mode the caller already owns the machine.
#
# The lock covers the test step only, because a Desktop session has one mouse
# and one keyboard focus. Fetch and build run outside the lock and may overlap
# another run's test step. See docs/adr/0007-queue-lock-and-isolation.md.
#
# Needs common.sh and run.sh sourced, and CLICKTEST_LIB_DIR set.

# One lock file, outside every per-run folder.
readonly LOCK_PATH='C:/clicktest/lock.txt'

# A waiting run polls every 5 seconds and names the holder every 30 seconds.
# It gives up after 15 minutes unless --wait says otherwise. A lock is stale
# once it is older than its own recorded timeout plus the grace period.
readonly LOCK_POLL_INTERVAL_SECONDS=5
readonly LOCK_REPORT_INTERVAL_SECONDS=30
readonly LOCK_DEFAULT_WAIT_MINUTES=15
readonly LOCK_STALE_GRACE_SECONDS=120

# validate_wait_minutes VALUE
# Succeeds when VALUE (the --wait flag) is a positive whole number.
validate_wait_minutes() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# caller_identity
# Prints "user@host" for this machine. It is stored in the lock so that a
# waiting run and `clicktest restore` can name the holder.
caller_identity() {
  local user host
  user="$(id -un 2>/dev/null || whoami)"
  host="$(hostname -s 2>/dev/null || hostname)"
  echo "${user}@${host}"
}

# format_epoch_utc EPOCH_SECONDS
# Prints EPOCH_SECONDS as an ISO-8601 UTC time, for messages. Tries the GNU
# date syntax first, then the BSD (macOS) one.
format_epoch_utc() {
  local epoch="$1"
  date -u -d "@$epoch" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null \
    || date -u -r "$epoch" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null
}

# format_lock_record RUN_ID CALLER START_EPOCH TIMEOUT_SECONDS
# Prints the lock file's content as KEY=value lines. START_EPOCH is the
# caller's clock (UTC seconds) when it took the lock. TIMEOUT_SECONDS is the
# run's --timeout, the longest its test step can last.
format_lock_record() {
  local run_id="$1" caller="$2" start_epoch="$3" timeout_seconds="$4"
  printf 'RUN_ID=%s\nCALLER=%s\nSTART_EPOCH=%s\nTIMEOUT_SECONDS=%s' \
    "$run_id" "$caller" "$start_epoch" "$timeout_seconds"
}

# parse_lock_record TEXT
# Reads a lock record into LOCK_RUN_ID, LOCK_CALLER, LOCK_START_EPOCH and
# LOCK_TIMEOUT_SECONDS. Fails when TEXT is empty, is "LOCK_ABSENT" (no lock
# file), or has no RUN_ID= line.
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
# True when the lock is older than TIMEOUT_SECONDS plus the grace period. No
# live run holds it that long, because the Run command ends its own test step
# at the timeout. The two epochs come from two callers' clocks. The grace
# period absorbs a small difference between them.
lock_is_stale() {
  local start_epoch="$1" timeout_seconds="$2" now_epoch="$3"
  (( now_epoch - start_epoch > timeout_seconds + LOCK_STALE_GRACE_SECONDS ))
}

# --- Functions that touch the Target ---
# Tests replace these. See tests/clicktest/lock_cmd_test.sh.

# lock_try_acquire TARGET CONTENT
# Creates the lock file with CONTENT, atomically (lock_acquire.ps1). Prints
# "LOCK_RESULT=acquired", or "LOCK_RESULT=held" followed by the holder's
# record, or "LOCK_RESULT=error ..." when the attempt could not be made.
lock_try_acquire() {
  local target="$1" content="$2"
  local script
  script="$(render_template "$CLICKTEST_LIB_DIR/lock_acquire.ps1" "LOCK_PATH=$LOCK_PATH" "CONTENT=$content")"
  ssh_exec_script "$target" "$script"
}

# lock_read TARGET
# Prints the lock file's content, or "LOCK_ABSENT" when there is none.
lock_read() {
  local target="$1"
  ssh_exec "$target" "if (Test-Path -LiteralPath '$LOCK_PATH') { Get-Content -LiteralPath '$LOCK_PATH' } else { Write-Output 'LOCK_ABSENT' }" 2>/dev/null
}

# release_lock TARGET RUN_ID
# Removes the lock file if RUN_ID still owns it (lock_release.ps1). Safe to
# call twice. run.sh calls it as soon as the test step ends, so the next run
# does not wait for the Evidence copy, and again from its EXIT trap.
release_lock() {
  local target="$1" run_id="$2"
  local script
  script="$(render_template "$CLICKTEST_LIB_DIR/lock_release.ps1" "LOCK_PATH=$LOCK_PATH" "RUN_ID=$run_id")"
  ssh_exec_script "$target" "$script"
}

# lock_force_release TARGET
# Removes the lock file, whoever owns it. Only for taking over a stale lock.
lock_force_release() {
  local target="$1"
  ssh_exec "$target" "Remove-Item -LiteralPath '$LOCK_PATH' -Force -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
}

# lock_end_stale_run TARGET STALE_RUN_ID
# Ends a stale run: kills its process tree, then ends and deletes its
# scheduled tasks. The kill comes first because `schtasks /end` does not
# reach the dotnet and testhost child processes.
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
# Deletes per-run folders older than 24 hours, except the run ids listed
# (run_cleanup.ps1). Callers ignore a failure.
run_cleanup_old_folders() {
  local target="$1" spare_csv="$2"
  local script
  script="$(render_template "$CLICKTEST_LIB_DIR/run_cleanup.ps1" "RUN_REMOTE_BASE_DIR=$RUN_REMOTE_BASE_DIR" "SPARE_RUN_IDS=$spare_csv")"
  ssh_exec_script "$target" "$script"
}

# --- The queue ---

# acquire_lock TARGET RUN_ID CALLER TIMEOUT_SECONDS WAIT_SECONDS
#              [POLL_INTERVAL_SECONDS] [REPORT_INTERVAL_SECONDS]
# Takes the lock. Waits while another run holds it, and takes over a stale
# one. Returns 0 when acquired, 6 when WAIT_SECONDS passed and the Target is
# still busy, 2 when the Target could not be reached. Tests pass small
# intervals so they do not really wait.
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
      # The holder released the lock between our attempt and our read of it.
      # Retry at once.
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
