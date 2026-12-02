#!/usr/bin/env bash
# Unit tests for cmd_run's own branching, with run_probe faked out the same
# way tests/clicktest/check_test.sh fakes it for cmd_check -- no network and
# no Target. This covers the readiness-precheck exits (3): an unreachable
# Target, a not-ready Target, and specifically a disconnected Desktop
# session, which must name the restore command (Spec acceptance criterion;
# this path cannot be produced live without a Remote Desktop connection, so
# it is proven here instead -- see the ticket's report).
#
# Everything past the readiness precheck (fetch, build, the scheduled task,
# timeout, Evidence collection) needs a real Target and is demonstrated by
# hand; see docs/adr/0003-run-over-ssh.md.
# Run with:
#   bash tests/clicktest/run_cmd_test.sh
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
# shellcheck source=../../lib/clicktest/restore.sh
source "$CLICKTEST_LIB_DIR/restore.sh"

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

# --- A throwaway, clean, pushed repo, so cmd_run's preconditions pass and
# every test below reaches the readiness precheck.
tmp_repo="$(mktemp -d)"
tmp_remote="$(mktemp -d)"
cleanup_tmp() { rm -rf "$tmp_repo" "$tmp_remote"; }
trap cleanup_tmp EXIT

git init -q --bare "$tmp_remote"
git init -q "$tmp_repo"
git -C "$tmp_repo" config user.email "test@example.com"
git -C "$tmp_repo" config user.name "Test"
git -C "$tmp_repo" remote add origin "$tmp_remote"
echo "one" > "$tmp_repo/file.txt"
git -C "$tmp_repo" add file.txt
git -C "$tmp_repo" commit -q -m "first"
git -C "$tmp_repo" push -q origin HEAD:refs/heads/main

run_cmd_run_with_fake_probe() {
  # $1: the fake run_probe body (a function definition is eval'd). Each
  # call's own evidence/ dir is removed afterwards, so it does not make the
  # next call see a dirty tree.
  eval "run_probe() { $1 ; }"
  local out status
  out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "$tmp_repo" ) 2>&1)"
  status=$?
  rm -rf "$tmp_repo/evidence"
  printf '%s\n%s' "$status" "$out"
}

# --- Unreachable Target (the probe returns no report at all) ---

result="$(run_cmd_run_with_fake_probe 'return 255')"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "3" "$status" "cmd_run exits 3 when the Target cannot be reached"
assert_contains "$output" "Could not reach" "cmd_run names the unreachable Target"
assert_contains "$output" "Evidence: evidence/" "cmd_run still ends with the Evidence line on exit 3 (unreachable)"

# --- Not ready, but reached, for an ordinary reason (not disconnected) ---

result="$(run_cmd_run_with_fake_probe 'echo "READY=false
RESOLUTION=800x600
REASON=Screen resolution 800x600 is below the minimum 1024x768."'
)"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "3" "$status" "cmd_run exits 3 when the Target reports not ready"
assert_contains "$output" "below the minimum" "cmd_run lists the readiness reason"
tests_run=$((tests_run + 1))
if [[ "$output" == *"restore"* ]]; then
  echo "FAIL: cmd_run should not mention 'restore' for a reason unrelated to the Desktop session"
  failures=$((failures + 1))
else
  echo "PASS: cmd_run does not name the restore command for an unrelated not-ready reason"
fi

# --- Disconnected Desktop session: must name the restore command (Spec
# acceptance criterion; this is the path that cannot be produced live
# without a Remote Desktop connection -- see judge.ps1's own wording, which
# this reuses verbatim).

result="$(run_cmd_run_with_fake_probe 'echo "READY=false
RESOLUTION=1024x768
REASON=The Desktop session is disconnected (state: Disconnected). Reconnect it, then run '"'"'clicktest check'"'"' again."'
)"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "3" "$status" "cmd_run exits 3 when the Desktop session is disconnected"
assert_contains "$output" "disconnected" "cmd_run's message still carries the probe's own reason"
assert_contains "$output" "clicktest restore --target ssh://agent@unreachable-or-fake-host" "cmd_run names the exact restore command, with the Target, when the session is disconnected"

# --- Spec acceptance criterion: "The Run command never restores by itself."
# cmd_run must only ever *name* the restore command in its message above, and
# never call restore.sh's own functions -- not even on exactly the
# disconnected-session path just exercised, which is the one case someone
# might be tempted to "helpfully" auto-restore. move_session_to_console and
# reboot_target are faked here (not run_probe, which is restore's own, not
# run's) purely to detect a call; cmd_run's own readiness precheck above
# already covers the branching, so this only asserts the call count.
move_calls_file="$(mktemp)"
reboot_calls_file="$(mktemp)"
move_session_to_console() { echo x >> "$move_calls_file"; }
reboot_target() { echo x >> "$reboot_calls_file"; }

run_cmd_run_with_fake_probe 'echo "READY=false
RESOLUTION=1024x768
REASON=The Desktop session is disconnected (state: Disconnected). Reconnect it, then run '"'"'clicktest check'"'"' again."' >/dev/null

move_calls="$(wc -l < "$move_calls_file" | tr -d ' ')"
reboot_calls="$(wc -l < "$reboot_calls_file" | tr -d ' ')"
assert_eq "0" "$move_calls" "cmd_run never calls move_session_to_console itself (it only names the restore command)"
assert_eq "0" "$reboot_calls" "cmd_run never calls reboot_target itself"
rm -f "$move_calls_file" "$reboot_calls_file"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
