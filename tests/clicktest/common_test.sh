#!/usr/bin/env bash
# Unit tests for lib/clicktest/common.sh: address parsing and target resolution.
# Pure bash, no network and no Windows machine needed. Run with:
#   bash tests/clicktest/common_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
# shellcheck source=../../lib/clicktest/common.sh
source "$repo_root/lib/clicktest/common.sh"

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

# --- validate_address ---

if validate_address "local"; then
  echo "PASS: validate_address accepts 'local'"
else
  echo "FAIL: validate_address should accept 'local'"
  failures=$((failures + 1))
fi
tests_run=$((tests_run + 1))

if validate_address "ssh://user@host"; then
  echo "PASS: validate_address accepts 'ssh://user@host'"
else
  echo "FAIL: validate_address should accept 'ssh://user@host'"
  failures=$((failures + 1))
fi
tests_run=$((tests_run + 1))

if validate_address "ssh://user@host:2222"; then
  echo "PASS: validate_address accepts 'ssh://user@host:2222'"
else
  echo "FAIL: validate_address should accept 'ssh://user@host:2222'"
  failures=$((failures + 1))
fi
tests_run=$((tests_run + 1))

for bad in "ssh://host" "ssh://user@" "ssh://user@host:" "ssh://user@host:abc" "foo" "" "Local" "SSH://user@host"; do
  tests_run=$((tests_run + 1))
  if validate_address "$bad"; then
    echo "FAIL: validate_address should reject '$bad'"
    failures=$((failures + 1))
  else
    echo "PASS: validate_address rejects '$bad'"
  fi
done

# --- resolve_target ---

unset CLICKTEST_TARGET
result="$(resolve_target "ssh://user@flag-host" 2>&1)"
assert_eq "ssh://user@flag-host" "$result" "resolve_target prefers --target over an unset CLICKTEST_TARGET"

export CLICKTEST_TARGET="ssh://user@env-host"
result="$(resolve_target "ssh://user@flag-host")"
assert_eq "ssh://user@flag-host" "$result" "resolve_target prefers --target over CLICKTEST_TARGET"

result="$(resolve_target "")"
assert_eq "ssh://user@env-host" "$result" "resolve_target falls back to CLICKTEST_TARGET when --target is empty"

unset CLICKTEST_TARGET
set +e
error_output="$(resolve_target "" 2>&1)"
error_status=$?
set -e 2>/dev/null || true
tests_run=$((tests_run + 1))
if [[ "$error_status" -eq 5 ]]; then
  echo "PASS: resolve_target exits 5 when neither --target nor CLICKTEST_TARGET is given"
else
  echo "FAIL: resolve_target should exit 5 when neither is given (got $error_status)"
  failures=$((failures + 1))
fi
assert_contains "$error_output" "--target" "the 'neither given' error names --target"
assert_contains "$error_output" "CLICKTEST_TARGET" "the 'neither given' error names CLICKTEST_TARGET"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
