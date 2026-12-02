#!/usr/bin/env bash
# Black-box tests for the clicktest entrypoint's dispatch: no network call is
# reachable from here (a malformed/missing Target is always caught before
# probing), so these run the real ./clicktest binary as a subprocess. Run
# with:
#   bash tests/clicktest/dispatch_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
clicktest="$repo_root/clicktest"

failures=0
tests_run=0

assert_status() {
  local expected="$1" actual="$2" message="$3"
  tests_run=$((tests_run + 1))
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL: $message (expected exit $expected, got $actual)"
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

tests_run=$((tests_run + 1))
if [[ -x "$clicktest" ]]; then
  echo "PASS: ./clicktest is executable"
else
  echo "FAIL: ./clicktest should be executable"
  failures=$((failures + 1))
fi

unset CLICKTEST_TARGET

out="$("$clicktest" 2>&1)"; status=$?
assert_status "5" "$status" "no subcommand at all exits 5"
assert_contains "$out" "check" "the no-subcommand message mentions the known subcommands"

out="$("$clicktest" bogus 2>&1)"; status=$?
assert_status "5" "$status" "an unknown subcommand exits 5"

out="$("$clicktest" check 2>&1)"; status=$?
assert_status "5" "$status" "check with neither --target nor CLICKTEST_TARGET exits 5"
assert_contains "$out" "--target" "it names --target"
assert_contains "$out" "CLICKTEST_TARGET" "it names CLICKTEST_TARGET"

out="$("$clicktest" check --target 2>&1)"; status=$?
assert_status "5" "$status" "check with --target but no value exits 5"

out="$("$clicktest" check --target not-a-valid-address 2>&1)"; status=$?
assert_status "5" "$status" "check with a malformed address exits 5"
assert_contains "$out" "Malformed" "it says the address is malformed"

out="$(CLICKTEST_TARGET=ssh://user@host "$clicktest" check --unknown-flag 2>&1)"; status=$?
assert_status "5" "$status" "an unknown flag exits 5"

# `run --target local` is ticket #45; it must fail clearly, not silently do
# nothing or crash, until it is built.
out="$("$clicktest" run --target local 2>&1)"; status=$?
tests_run=$((tests_run + 1))
if [[ "$status" -ne 0 ]]; then
  echo "PASS: 'run --target local' is not yet implemented and does not pretend to succeed"
else
  echo "FAIL: 'run --target local' should not exit 0 before it is built"
  failures=$((failures + 1))
fi
assert_contains "$out" "not yet" "'run --target local' says it is not yet implemented"

# ssh:// mode's own flag validation (dirty-tree/unpushed-commit/Target
# behaviour is covered by tests/clicktest/run_test.sh's pure helpers, and
# demonstrated live against a real Target; it is not re-tested here).
out="$("$clicktest" run --target not-a-valid-address 2>&1)"; status=$?
assert_status "5" "$status" "run with a malformed address exits 5"
assert_contains "$out" "Malformed" "it says the address is malformed"

out="$("$clicktest" run --target ssh://user@host --timeout 0 2>&1)"; status=$?
assert_status "5" "$status" "run with a zero --timeout exits 5"
assert_contains "$out" "timeout" "it names --timeout in the error"

out="$("$clicktest" run --target ssh://user@host --timeout abc 2>&1)"; status=$?
assert_status "5" "$status" "run with a non-numeric --timeout exits 5"

# restore's own decision logic (move to console/re-check/reboot-if-still-
# failing) is covered by tests/clicktest/restore_test.sh with run_probe,
# move_session_to_console and reboot_target faked out; here only the
# dispatch-level call shapes are checked (ticket #44).
out="$("$clicktest" restore --target local 2>&1)"; status=$?
assert_status "5" "$status" "restore --target local exits 5 (a local session has no Remote Desktop session to restore)"
assert_contains "$out" "local" "it names 'local'"

out="$("$clicktest" restore --target not-a-valid-address 2>&1)"; status=$?
assert_status "5" "$status" "restore with a malformed address exits 5"
assert_contains "$out" "Malformed" "it says the address is malformed"

out="$("$clicktest" restore 2>&1)"; status=$?
assert_status "5" "$status" "restore with neither --target nor CLICKTEST_TARGET exits 5"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
