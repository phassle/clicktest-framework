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

# `run --target local` (ticket #45) is not re-dispatched here: unlike every
# other case in this file, it does real work (dotnet restore/build/test)
# rather than failing fast on a bad call, so it is not something a fast
# black-box smoke test should invoke for real. Its call-level validation
# (malformed address, bad --timeout) is identical to ssh:// mode's and
# already covered below; its own branching (build fail/test fail/timeout/
# pass, and that it skips the dirty-tree/unpushed-commit checks) is unit-
# tested with dotnet faked out in tests/clicktest/run_local_cmd_test.sh, and
# the real build-and-test is demonstrated live on the hosted runner and
# against the Target; see the ticket's report.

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

# `--target local`'s own call-level validation fails the same way, before it
# ever reaches dotnet (validate_timeout_seconds runs before the local/ssh
# branch in cmd_run).
out="$("$clicktest" run --target local --timeout 0 2>&1)"; status=$?
assert_status "5" "$status" "run --target local with a zero --timeout exits 5, without touching dotnet"
assert_contains "$out" "timeout" "it names --timeout in the error"

# Ticket #50: --wait's own call-level validation (validate_wait_minutes runs
# before the lock is ever attempted, the same way --timeout's does); the
# queue/lock's own behaviour is unit-tested in tests/clicktest/lock_cmd_test.sh
# and tests/clicktest/run_cmd_test.sh, and demonstrated live against a real
# Target.
out="$("$clicktest" run --target ssh://user@host --wait 0 2>&1)"; status=$?
assert_status "5" "$status" "run with a zero --wait exits 5"
assert_contains "$out" "wait" "it names --wait in the error"

out="$("$clicktest" run --target ssh://user@host --wait abc 2>&1)"; status=$?
assert_status "5" "$status" "run with a non-numeric --wait exits 5"

out="$("$clicktest" run --wait 2>&1)"; status=$?
assert_status "5" "$status" "run with --wait but no value exits 5"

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

# Ticket #50: --force is a recognised flag (not "Unknown option"), even
# though this call still exits 5 for the pre-existing "--target local has no
# Remote Desktop session" reason, which runs before the lock/force check.
out="$("$clicktest" restore --target local --force 2>&1)"; status=$?
assert_status "5" "$status" "restore --target local --force still exits 5 (local has no session to restore)"
assert_contains "$out" "local" "it still names 'local', not an 'Unknown option' complaint about --force"
tests_run=$((tests_run + 1))
if [[ "$out" == *"Unknown option"* ]]; then
  echo "FAIL: --force should be a recognised flag"
  failures=$((failures + 1))
else
  echo "PASS: --force is parsed as a recognised flag"
fi

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
