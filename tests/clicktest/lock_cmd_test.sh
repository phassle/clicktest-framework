#!/usr/bin/env bash
# Unit tests for lib/clicktest/lock.sh's acquire_lock: the waiting/reporting/
# stale-takeover/giving-up orchestration from ticket #33's decision, with
# lock_try_acquire, lock_end_stale_run and lock_force_release faked out the
# same way run_cmd_test.sh fakes run_probe -- no network and no Target. The
# real atomic file creation, release and stale-run teardown need a real
# Target and are demonstrated by hand; see the ticket's report and
# docs/adr/0007-queue-lock-and-isolation.md.
#
# acquire_lock's own POLL_INTERVAL_SECONDS/REPORT_INTERVAL_SECONDS are
# injectable (the same "real clock by default, overridden in tests" idiom
# run.sh's generate_run_id uses), so these tests use tiny values and finish
# in a couple of real seconds rather than the real 5s/30s.
# Run with:
#   bash tests/clicktest/lock_cmd_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
export CLICKTEST_LIB_DIR="$repo_root/lib/clicktest"
# shellcheck source=../../lib/clicktest/common.sh
source "$CLICKTEST_LIB_DIR/common.sh"
# shellcheck source=../../lib/clicktest/check.sh
source "$CLICKTEST_LIB_DIR/check.sh"
# shellcheck source=../../lib/clicktest/run.sh
source "$CLICKTEST_LIB_DIR/run.sh"
# shellcheck source=../../lib/clicktest/lock.sh
source "$CLICKTEST_LIB_DIR/lock.sh"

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

assert_not_contains() {
  local haystack="$1" needle="$2" message="$3"
  tests_run=$((tests_run + 1))
  if [[ "$haystack" == *"$needle"* ]]; then
    echo "FAIL: $message"
    echo "  expected NOT to contain: $needle"
    echo "  actual:                  $haystack"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

# Every call counter below is a file, not a bash variable: acquire_lock's own
# output is captured via a command substitution (a subshell), so a plain
# variable bumped inside a faked function would be invisible once the
# substitution ends -- the same reason restore_test.sh counts with files.
new_counter() { mktemp; }
bump_counter() { echo x >> "$1"; }
count_of() { wc -l < "$1" | tr -d ' '; }

# --- Acquired on the first try: no wait message at all ---------------------

acquire_calls_file="$(new_counter)"
lock_try_acquire() { bump_counter "$acquire_calls_file"; echo 'LOCK_RESULT=acquired'; }
out="$(acquire_lock "ssh://agent@host" "run-1" "agent@mac" "600" "900" "1" "1" 2>&1)"
status=$?
assert_eq "0" "$status" "acquire_lock returns 0 when the lock is free on the first try"
assert_eq "1" "$(count_of "$acquire_calls_file")" "acquire_lock tries exactly once when the lock is immediately free"
assert_not_contains "$out" "busy" "acquire_lock prints nothing about waiting when it never had to wait"
rm -f "$acquire_calls_file"

# --- Held, then free: exactly one 'starts to wait' message ------------------

acquire_calls_file="$(new_counter)"
lock_try_acquire() {
  bump_counter "$acquire_calls_file"
  if [[ "$(count_of "$acquire_calls_file")" -eq 1 ]]; then
    echo "LOCK_RESULT=held"
    format_lock_record "run-0" "other@host" "$(date -u +%s)" "600"
  else
    echo 'LOCK_RESULT=acquired'
  fi
}
out="$(acquire_lock "ssh://agent@host" "run-1" "agent@mac" "600" "900" "1" "30" 2>&1)"
status=$?
assert_eq "0" "$status" "acquire_lock returns 0 once the holder releases the lock"
assert_contains "$out" "Target busy: held by other@host (run run-0)" "acquire_lock names the holder's caller and run id when it starts to wait"
occurrences="$(grep -c "Target busy" <<< "$out")"
assert_eq "1" "$occurrences" "acquire_lock prints the 'starts to wait' message exactly once"
rm -f "$acquire_calls_file"

# --- Held throughout, and the 30-second (here: 1-second) report fires ------

acquire_calls_file="$(new_counter)"
lock_try_acquire() {
  bump_counter "$acquire_calls_file"
  echo "LOCK_RESULT=held"
  format_lock_record "run-0" "other@host" "$(date -u +%s)" "600"
}
out="$(acquire_lock "ssh://agent@host" "run-1" "agent@mac" "600" "3" "1" "1" 2>&1)"
status=$?
assert_eq "6" "$status" "acquire_lock gives up (returns 6) once the wait budget is exceeded"
assert_contains "$out" "Still waiting for the Target" "acquire_lock re-reports the holder while still waiting (the 30s-interval message)"
assert_contains "$out" "Gave up waiting" "acquire_lock says it gave up"
assert_contains "$out" "other@host (run run-0)" "acquire_lock's giving-up message still names the holder"
rm -f "$acquire_calls_file"

# --- Stale lock: taken over, ending the stale run's task/processes --------

acquire_calls_file="$(new_counter)" end_calls_file="$(new_counter)" force_release_calls_file="$(new_counter)"
lock_try_acquire() {
  bump_counter "$acquire_calls_file"
  local n; n="$(count_of "$acquire_calls_file")"
  if [[ "$n" -le 1 ]]; then
    # A lock whose recorded timeout (60s) plus the 2-minute grace has long
    # passed -- stale from the very first poll.
    echo "LOCK_RESULT=held"
    format_lock_record "stale-run" "other@host" "100" "60"
  else
    echo 'LOCK_RESULT=acquired'
  fi
}
lock_end_stale_run() { bump_counter "$end_calls_file"; }
lock_force_release() { bump_counter "$force_release_calls_file"; }
out="$(acquire_lock "ssh://agent@host" "run-1" "agent@mac" "600" "900" "1" "30" 2>&1)"
status=$?
assert_eq "0" "$status" "acquire_lock returns 0 after taking over a stale lock"
assert_contains "$out" "is stale" "acquire_lock says the lock is stale"
assert_contains "$out" "Taking over" "acquire_lock says it is taking over"
assert_eq "1" "$(count_of "$end_calls_file")" "acquire_lock ends the stale run's task and processes exactly once"
assert_eq "1" "$(count_of "$force_release_calls_file")" "acquire_lock force-releases the stale lock exactly once"
rm -f "$acquire_calls_file" "$end_calls_file" "$force_release_calls_file"

# --- The Target itself cannot be reached to even attempt the lock ---------

lock_try_acquire() { echo "LOCK_RESULT=error message=ssh: connection refused"; }
out="$(acquire_lock "ssh://agent@unreachable" "run-1" "agent@mac" "600" "900" "1" "1" 2>&1)"
status=$?
assert_eq "2" "$status" "acquire_lock returns 2 when it cannot even attempt the lock"
assert_contains "$out" "Could not negotiate the lock" "acquire_lock's message explains it could not reach the Target"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
