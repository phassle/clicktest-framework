#!/usr/bin/env bash
# Unit tests for lib/clicktest/lock.sh's pure helpers: lock record
# formatting/parsing, staleness arithmetic, --wait validation and the
# epoch-to-UTC-string formatter. None of these touch ssh or a Target;
# acquire_lock's own waiting/stale-takeover orchestration (with the
# Target-touching functions faked out) is covered separately in
# tests/clicktest/lock_cmd_test.sh, the same way run_test.sh and
# run_cmd_test.sh split run.sh's pure helpers from its own branching.
# Run with:
#   bash tests/clicktest/lock_test.sh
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

assert_true() {
  local message="$2"
  tests_run=$((tests_run + 1))
  if eval "$1"; then
    echo "PASS: $message"
  else
    echo "FAIL: $message"
    failures=$((failures + 1))
  fi
}

assert_false() {
  local message="$2"
  tests_run=$((tests_run + 1))
  if eval "$1"; then
    echo "FAIL: $message (expected to fail)"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

# --- validate_wait_minutes ---

assert_true 'validate_wait_minutes "15"' "validate_wait_minutes accepts 15"
assert_true 'validate_wait_minutes "1"' "validate_wait_minutes accepts 1"
assert_false 'validate_wait_minutes "0"' "validate_wait_minutes rejects 0"
assert_false 'validate_wait_minutes "-5"' "validate_wait_minutes rejects a negative number"
assert_false 'validate_wait_minutes "abc"' "validate_wait_minutes rejects non-numeric input"
assert_false 'validate_wait_minutes "1.5"' "validate_wait_minutes rejects a fraction"
assert_false 'validate_wait_minutes ""' "validate_wait_minutes rejects an empty string"

# --- caller_identity ---

result="$(caller_identity)"
assert_contains "$result" "@" "caller_identity joins a user and a host with '@'"

# --- format_lock_record / parse_lock_record ---

content="$(format_lock_record "20260115T090000Z-abc1234-wxyz" "agent@mac" "1768468800" "600")"
parse_lock_record "$content"
assert_eq "20260115T090000Z-abc1234-wxyz" "$LOCK_RUN_ID" "parse_lock_record reads RUN_ID= from format_lock_record's own output"
assert_eq "agent@mac" "$LOCK_CALLER" "parse_lock_record reads CALLER="
assert_eq "1768468800" "$LOCK_START_EPOCH" "parse_lock_record reads START_EPOCH="
assert_eq "600" "$LOCK_TIMEOUT_SECONDS" "parse_lock_record reads TIMEOUT_SECONDS="

tests_run=$((tests_run + 1))
if parse_lock_record ""; then
  echo "FAIL: parse_lock_record should fail on an empty string (no lock)"
  failures=$((failures + 1))
else
  echo "PASS: parse_lock_record fails on an empty string (no RUN_ID=)"
fi

tests_run=$((tests_run + 1))
if parse_lock_record "LOCK_ABSENT"; then
  echo "FAIL: parse_lock_record should fail on lock_read's own 'no lock' marker"
  failures=$((failures + 1))
else
  echo "PASS: parse_lock_record fails on lock_read's 'LOCK_ABSENT' marker"
fi

# A Windows Target ends its lines with CRLF.
crlf_content=$'RUN_ID=run-1\r\nCALLER=agent@host\r\nSTART_EPOCH=100\r\nTIMEOUT_SECONDS=600\r\n'
parse_lock_record "$crlf_content"
assert_eq "run-1" "$LOCK_RUN_ID" "parse_lock_record strips the CR of a CRLF lock record"
assert_eq "agent@host" "$LOCK_CALLER" "parse_lock_record strips the CR from CALLER= too"

# A trailing "LOCK_RESULT=held" line (lock_try_acquire's own marker) is not
# part of the record itself -- acquire_lock strips it before calling
# parse_lock_record (see lock_cmd_test.sh), so parse_lock_record here is only
# ever handed the record's own lines.

# --- lock_is_stale ---

assert_false 'lock_is_stale "1000" "600" "1600"' "lock_is_stale is false exactly at start+timeout (no grace consumed yet)"
assert_false 'lock_is_stale "1000" "600" "1719"' "lock_is_stale is false just inside the 2-minute grace (start+timeout+120)"
assert_true 'lock_is_stale "1000" "600" "1721"' "lock_is_stale is true just past start+timeout+120"
assert_false 'lock_is_stale "1000" "600" "1000"' "lock_is_stale is false right when the lock was taken"

# --- format_epoch_utc ---

result="$(format_epoch_utc "1768468800")"
assert_eq "2026-01-15T09:20:00Z" "$result" "format_epoch_utc renders a known epoch as an ISO-8601 UTC string"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
