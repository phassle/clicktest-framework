#!/usr/bin/env bash
# Unit tests for lib/clicktest/explore.sh's pure helpers: explore id
# generation, the local state file's round trip, argument validation, the
# base64 encoding explore_act.ps1 decodes, and run_in_desktop_session's own
# branching (ssh_exec/ssh_write_remote_file/schtasks faked out, the same way
# tests/clicktest/run_test.sh's own helpers are tested). None of these touch
# ssh or pwsh for real. Run with:
#   bash tests/clicktest/explore_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
export CLICKTEST_LIB_DIR="$repo_root/lib/clicktest"
# shellcheck source=../../lib/clicktest/common.sh
source "$CLICKTEST_LIB_DIR/common.sh"
# shellcheck source=../../lib/clicktest/run.sh
source "$CLICKTEST_LIB_DIR/run.sh"
# shellcheck source=../../lib/clicktest/explore.sh
source "$CLICKTEST_LIB_DIR/explore.sh"

failures=0
tests_run=0

assert_eq() {
  local expected="$1" actual="$2" message="$3"
  tests_run=$((tests_run + 1))
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL: $message"
    echo "  expected: $expected"
    echo "  actual:   $actual"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" message="$3"
  tests_run=$((tests_run + 1))
  if [[ "$haystack" != *"$needle"* ]]; then
    echo "FAIL: $message"
    echo "  expected to contain: $needle"
    echo "  actual:              $haystack"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

assert_true() {
  local condition="$1" message="$2"
  tests_run=$((tests_run + 1))
  if ! eval "$condition"; then
    echo "FAIL: $message"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

assert_false() {
  local condition="$1" message="$2"
  tests_run=$((tests_run + 1))
  if eval "$condition"; then
    echo "FAIL: $message (expected to fail)"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

# --- generate_explore_id ---------------------------------------------------

assert_eq "explore-abcd1234" "$(generate_explore_id 'abcd1234')" \
  "generate_explore_id prefixes the given suffix with 'explore-'"
assert_true '[[ "$(generate_explore_id)" =~ ^explore-[a-z0-9]{8}$ ]]' \
  "generate_explore_id defaults to an 8-char random suffix"
first_id="$(generate_explore_id)"
second_id="$(generate_explore_id)"
assert_true '[[ "$first_id" != "$second_id" ]]' \
  "generate_explore_id gives a different id on each call by default"

# --- resolve_explore_remote_dir --------------------------------------------

assert_eq "/repo/.clicktest-explore/explore-x" \
  "$(resolve_explore_remote_dir "local" "explore-x" "/repo")" \
  "resolve_explore_remote_dir uses a folder under the repo for local mode"
assert_eq "C:/clicktest/explore/explore-x" \
  "$(resolve_explore_remote_dir "ssh://agent@host" "explore-x" "/repo")" \
  "resolve_explore_remote_dir uses the Target's own base folder for ssh:// mode"

# --- validate_today_arg / validate_explore_action --------------------------

assert_true "validate_today_arg '2026-01-15'" "validate_today_arg accepts YYYY-MM-DD"
assert_false "validate_today_arg '2026/01/15'" "validate_today_arg rejects slashes"
assert_false "validate_today_arg '15-01-2026'" "validate_today_arg rejects day-first order"
assert_false "validate_today_arg 'today'" "validate_today_arg rejects a non-date word"

assert_true "validate_explore_action 'click'" "validate_explore_action accepts click"
assert_true "validate_explore_action 'type'" "validate_explore_action accepts type"
assert_true "validate_explore_action 'read'" "validate_explore_action accepts read"
assert_false "validate_explore_action 'hover'" "validate_explore_action rejects an unsupported action"

# --- base64_encode_text -----------------------------------------------------

round_tripped="$(printf '%s' "$(base64_encode_text "lind")" | base64 --decode)"
assert_eq "lind" "$round_tripped" "base64_encode_text round-trips a plain word"
round_tripped_quotes="$(printf '%s' "$(base64_encode_text "O'Brien \"lind\"")" | base64 --decode)"
assert_eq "O'Brien \"lind\"" "$round_tripped_quotes" \
  "base64_encode_text round-trips quotes that would otherwise break the rendered PowerShell script"

# --- write_explore_state / read_explore_state ------------------------------

tmp_state_dir="$(mktemp -d)"
cleanup_tmp_state() { rm -rf "$tmp_state_dir"; }
trap cleanup_tmp_state EXIT

state_file="$tmp_state_dir/state"
assert_false "read_explore_state '$state_file'" \
  "read_explore_state fails when no state file exists yet"

write_explore_state "$state_file" "explore-abcd1234" "ssh://agent@host" "C:/clicktest/explore/explore-abcd1234" "9040"
assert_true "read_explore_state '$state_file'" "read_explore_state succeeds once a state file has been written"
read_explore_state "$state_file"
assert_eq "explore-abcd1234" "$EXPLORE_STATE_EXPLORE_ID" "read_explore_state recovers the explore id"
assert_eq "ssh://agent@host" "$EXPLORE_STATE_TARGET" "read_explore_state recovers the Target"
assert_eq "C:/clicktest/explore/explore-abcd1234" "$EXPLORE_STATE_REMOTE_DIR" "read_explore_state recovers the remote directory"
assert_eq "9040" "$EXPLORE_STATE_PID" "read_explore_state recovers the process id"

# --- wrap_desktop_script -----------------------------------------------------

wrapped="$(wrap_desktop_script 'Do-Something' '/r/exitcode.txt' '/r/error.txt' '/r/done.txt')"
assert_contains "$wrapped" "Do-Something" "wrap_desktop_script keeps the original script text"
assert_contains "$wrapped" "try {" "wrap_desktop_script wraps the script in a try block"
assert_contains "$wrapped" "/r/done.txt" "wrap_desktop_script always writes the done marker, even in the catch block"
assert_contains "$wrapped" "/r/error.txt" "wrap_desktop_script captures a caught exception's message to the error file"

# --- run_in_desktop_session: local mode runs the script directly ----------

local_calls=0
ssh_exec_script() { local_calls=$((local_calls + 1)); return 0; }
run_in_desktop_session "local" "Write-Output hi" "/ignored" >/dev/null
assert_eq "1" "$local_calls" "run_in_desktop_session calls ssh_exec_script directly for local mode (no scheduled task)"

# --- run_in_desktop_session: ssh:// mode goes through a scheduled task ----

unset -f ssh_exec_script
task_created=0
task_run=0
task_ended=0
write_calls=0
ssh_write_remote_file() { write_calls=$((write_calls + 1)); return 0; }
ssh_exec() {
  local target="$1" command="$2"
  case "$command" in
    *"schtasks /create"*) task_created=$((task_created + 1)) ;;
    *"schtasks /run"*) task_run=$((task_run + 1)) ;;
    *"schtasks /end"*) task_ended=$((task_ended + 1)) ;;
  esac
  return 0
}
remote_path_exists() { return 0; } # the done marker is already there
remote_read_file() { echo "0"; } # exitcode.txt says success

run_in_desktop_session "ssh://agent@host" "Write-Output hi" "C:/clicktest/explore/explore-x" >/dev/null
status=$?
assert_eq "0" "$status" "run_in_desktop_session returns 0 when the task's exit code file says 0"
assert_eq "1" "$task_created" "run_in_desktop_session creates exactly one scheduled task per call"
assert_eq "1" "$task_run" "run_in_desktop_session runs the scheduled task it created"
assert_eq "1" "$task_ended" "run_in_desktop_session ends/deletes the scheduled task once done"
assert_eq "1" "$write_calls" "run_in_desktop_session writes exactly one script file to the Target"

# --- run_in_desktop_session: a non-zero exit code file is a failure --------

remote_read_file() { echo "1"; }
out="$(run_in_desktop_session "ssh://agent@host" "Write-Output hi" "C:/clicktest/explore/explore-x" 2>&1)"
status=$?
assert_eq "1" "$status" "run_in_desktop_session returns 1 when the task's exit code file says 1"
assert_contains "$out" "failed" "run_in_desktop_session reports the captured failure message"

# --- run_in_desktop_session: the done marker never appearing is a timeout --

remote_path_exists() { return 1; } # never appears
out="$(run_in_desktop_session "ssh://agent@host" "Write-Output hi" "C:/clicktest/explore/explore-x" 2 2>&1)"
status=$?
assert_eq "4" "$status" "run_in_desktop_session returns 4 on a timeout waiting for the done marker"
assert_contains "$out" "Timed out" "run_in_desktop_session names the timeout in its message"

if [[ "$failures" -eq 0 ]]; then
  echo "All $tests_run assertions passed."
else
  echo "$failures of $tests_run assertions failed."
fi
exit "$failures"
