#!/usr/bin/env bash
# Unit tests for lib/clicktest/check.sh: parsing a captured Readiness report,
# and the check subcommand's exit codes. run_probe (the one function that
# touches ssh/pwsh) is overridden with a fake below, so these tests need no
# network and no Target. Run with:
#   bash tests/clicktest/check_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
export CLICKTEST_LIB_DIR="$repo_root/lib/clicktest"
# shellcheck source=../../lib/clicktest/common.sh
source "$CLICKTEST_LIB_DIR/common.sh"
# shellcheck source=../../lib/clicktest/check.sh
source "$CLICKTEST_LIB_DIR/check.sh"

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

# --- parse_readiness_report ---

report="READY=true
RESOLUTION=1920x1080"
parse_readiness_report "$report"
assert_eq "true" "$READINESS_READY" "parse_readiness_report reads READY="
assert_eq "1920x1080" "$READINESS_RESOLUTION" "parse_readiness_report reads RESOLUTION="
assert_eq "0" "${#READINESS_REASONS[@]}" "a ready report has no reasons"

report="READY=false
RESOLUTION=800x600
REASON=Screen resolution 800x600 is below the minimum 1024x768.
REASON=git is not installed."
parse_readiness_report "$report"
assert_eq "false" "$READINESS_READY" "parse_readiness_report reads READY=false"
assert_eq "2" "${#READINESS_REASONS[@]}" "parse_readiness_report collects every REASON= line"
assert_contains "${READINESS_REASONS[0]}" "1024x768" "the first reason is kept in order"
assert_contains "${READINESS_REASONS[1]}" "git" "the second reason is kept in order"

tests_run=$((tests_run + 1))
if parse_readiness_report ""; then
  echo "FAIL: parse_readiness_report should fail on an empty report"
  failures=$((failures + 1))
else
  echo "PASS: parse_readiness_report fails on an empty report (no READY= line)"
fi

# --- cmd_check, with run_probe faked out ---

run_check_with_fake_probe() {
  # $1: the fake run_probe body (a function definition is eval'd), $2: --target value
  eval "run_probe() { $1 ; }"
  local out status
  out="$(cmd_check "$2" 2>&1)"
  status=$?
  printf '%s\n%s' "$status" "$out"
}

result="$(run_check_with_fake_probe 'echo "READY=true
RESOLUTION=1920x1080"' "ssh://user@host")"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "0" "$status" "cmd_check exits 0 when the probe reports Ready"
assert_contains "$output" "1920x1080" "cmd_check reports the resolution when Ready"

result="$(run_check_with_fake_probe 'echo "READY=false
RESOLUTION=800x600
REASON=Screen resolution 800x600 is below the minimum 1024x768."' "ssh://user@host")"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "3" "$status" "cmd_check exits 3 when the probe reports not Ready"
assert_contains "$output" "below the minimum" "cmd_check prints the reason when not Ready"

result="$(run_check_with_fake_probe 'return 1' "ssh://user@unreachable")"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "3" "$status" "cmd_check exits 3 when the Target cannot be reached"
assert_contains "$output" "Could not reach" "cmd_check names the unreachable Target"

tests_run=$((tests_run + 1))
out="$(cmd_check "not-a-valid-address" 2>&1)"
status=$?
if [[ "$status" -eq 5 ]]; then
  echo "PASS: cmd_check exits 5 for a malformed address, without probing"
else
  echo "FAIL: cmd_check should exit 5 for a malformed address (got $status)"
  failures=$((failures + 1))
fi
assert_contains "$out" "Malformed" "cmd_check's malformed-address message says so"

# A Windows Target ends its lines with CRLF.
report=$'READY=true\r\nRESOLUTION=1024x768\r\n'
parse_readiness_report "$report"
assert_eq "true" "$READINESS_READY" "parse_readiness_report strips the CR of a CRLF report"
assert_eq "1024x768" "$READINESS_RESOLUTION" "parse_readiness_report strips the CR from RESOLUTION="

# The probe exits non-zero for a Target that answered "not ready". That is a
# reached Target with reasons, not an unreachable one.
result="$(run_check_with_fake_probe 'printf "READY=false\nRESOLUTION=800x600\nREASON=git is not installed.\n"; return 1' "ssh://agent@host")"
assert_eq "3" "${result%%$'\n'*}" "a not-ready report with a failing probe exits 3"
assert_contains "$result" "git is not installed." "a not-ready report with a failing probe still lists the reasons"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
