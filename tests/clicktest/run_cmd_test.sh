#!/usr/bin/env bash
# Unit tests for cmd_run's own branching, with run_probe and every
# Target-touching lock.sh/common.sh primitive faked out -- no network and no
# Target. Ticket #50 moved the Readiness check to run after the lock is
# taken (fetching and building now happen first, outside the lock), so
# reaching the readiness-precheck exits (3) below needs the fetch, build and
# lock steps to succeed first; set_fake_remote_primitives below fakes those
# out generically so these tests stay about the Readiness-check branching
# they always were: an unreachable Target, a not-ready Target, and
# specifically a disconnected Desktop session, which must name the restore
# command (Spec acceptance criterion; this path cannot be produced live
# without a Remote Desktop connection, so it is proven here instead -- see
# the ticket's report). A dedicated "ticket #50" section further down pins
# the lock ordering (Readiness runs after the lock) and the --wait/exit-6
# path, with acquire_lock faked instead of its own internals (those are
# covered directly in tests/clicktest/lock_cmd_test.sh).
#
# Everything past the readiness precheck (the scheduled task, timeout,
# Evidence collection) and the real lock/fetch/build steps themselves need a
# real Target and are demonstrated by hand; see docs/adr/0003-run-over-ssh.md
# and docs/adr/0007-queue-lock-and-isolation.md.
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
# shellcheck source=../../lib/clicktest/lock.sh
source "$CLICKTEST_LIB_DIR/lock.sh"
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

# set_fake_remote_primitives: generic, successful fakes for every
# Target-touching step *before* the Readiness check (fetch, build, the lock)
# so a test only needs to control run_probe's outcome, the same way it did
# before ticket #50 reordered these steps. The lock's own contention/
# stale-takeover behaviour is exercised directly in lock_cmd_test.sh, not
# here, so acquire_lock is faked wholesale (like run_probe already is)
# rather than its own internals.
set_fake_remote_primitives() {
  ssh_exec() { return 0; }
  ssh_exec_script() { echo "build ok"; return 0; }
  ssh_send_archive() { cat >/dev/null; return 0; }
  lock_read() { echo "LOCK_ABSENT"; }
  run_cleanup_old_folders() { return 0; }
  acquire_lock() { return 0; }
  release_lock() { return 0; }
}

run_cmd_run_with_fake_probe() {
  # $1: the fake run_probe body (a function definition is eval'd). Each
  # call's own evidence/ dir is removed afterwards, so it does not make the
  # next call see a dirty tree.
  eval "run_probe() { $1 ; }"
  set_fake_remote_primitives
  local out status
  out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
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

# --- Ticket #50: the lock is acquired before the Readiness check runs
# (Spec acceptance criterion: "the Readiness check runs after the lock is
# taken"). order_file records which happened first.

order_file="$(mktemp)"
ssh_exec() { return 0; }
ssh_exec_script() { echo "build ok"; return 0; }
ssh_send_archive() { cat >/dev/null; return 0; }
lock_read() { echo "LOCK_ABSENT"; }
run_cleanup_old_folders() { return 0; }
release_lock() { return 0; }
acquire_lock() { echo "lock" >> "$order_file"; return 0; }
# run_probe reports not-ready, so cmd_run exits 3 right after the Readiness
# check instead of going on to the scheduled-task wait loop (a real timing
# loop this file never exercises -- see its header comment); the ordering
# this test pins only needs acquire_lock to run, then run_probe, in that
# order, which a not-ready report already proves just as well as a ready one.
run_probe() { echo "probe" >> "$order_file"; echo "READY=false
RESOLUTION=1024x768
REASON=git is not installed."; }

out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
status=$?
rm -rf "$tmp_repo/evidence"
assert_eq "3" "$status" "cmd_run exits 3 when the lock is acquired but the post-lock Readiness check reports not ready"
assert_eq "lock
probe" "$(cat "$order_file")" "cmd_run acquires the lock before it runs the Readiness check"
rm -f "$order_file"

# --- Ticket #50: a readiness failure after the lock is held releases the
# lock (so a Target that is not ready does not stay blocked for someone
# else), via the EXIT trap alone -- there is no explicit release_lock call
# on this path any more (see run.sh's own comment by the Readiness check).
# This is also the regression test for the bug the ticket's report
# describes: a trap that reads "$target"/"$run_id" as *local* variables
# measurably behaved differently across bash versions (one bash found them
# unset by the time the trap fired, silently skipping the release under
# `set -u`); release_calls_file below captures the exact arguments
# release_lock was called with, so a regression back to that bug would show
# up as either zero calls or a call with an empty target/run_id, not just a
# wrong count.

release_calls_file="$(mktemp)"
ssh_exec() { return 0; }
ssh_exec_script() { echo "build ok"; return 0; }
ssh_send_archive() { cat >/dev/null; return 0; }
lock_read() { echo "LOCK_ABSENT"; }
run_cleanup_old_folders() { return 0; }
acquire_lock() { return 0; }
release_lock() { echo "$1|$2" >> "$release_calls_file"; return 0; }
run_probe() { return 255; }
out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
status=$?
rm -rf "$tmp_repo/evidence"
assert_eq "3" "$status" "cmd_run exits 3 when the Target is unreachable at the post-lock Readiness check"
assert_eq "1" "$(wc -l < "$release_calls_file" | tr -d ' ')" "cmd_run releases the lock (via the EXIT trap) when the post-lock Readiness check fails"
assert_eq "ssh://agent@unreachable-or-fake-host" "$(cut -d'|' -f1 "$release_calls_file")" "the trap's release_lock call carries the real target, not an unset/empty one"
run_id_in_message="$(grep -o 'Run [^:]*' <<< "$out" | head -1 | cut -d' ' -f2)"
assert_eq "$run_id_in_message" "$(cut -d'|' -f2 "$release_calls_file")" "the trap's release_lock call carries this run's own run id, not an unset/empty one"
assert_not_contains "$out" "unbound variable" "the EXIT trap never raises an unbound-variable error under set -u"
rm -f "$release_calls_file"

# --- Ticket #50: acquire_lock giving up (busy Target) maps to exit 6 -------

ssh_exec() { return 0; }
ssh_exec_script() { echo "build ok"; return 0; }
ssh_send_archive() { cat >/dev/null; return 0; }
lock_read() { echo "LOCK_ABSENT"; }
run_cleanup_old_folders() { return 0; }
release_lock() { return 0; }
acquire_lock() { echo "Gave up waiting for the Target" >&2; return 6; }
out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
status=$?
rm -rf "$tmp_repo/evidence"
assert_eq "6" "$status" "cmd_run exits 6 when acquire_lock gives up on a busy Target"
assert_contains "$out" "Evidence: evidence/" "cmd_run still ends with the Evidence line on exit 6"

# --- Ticket #50: the build step's own timeout maps to exit 4, the same
# code the test step's own timeout uses, and never reaches the lock or the
# Readiness check (a build that had to be killed should not go on to take
# the lock for a test step that was never going to run). acquire_lock and
# run_probe are fakes that only record a call, so this also proves neither
# one runs. ---

build_timeout_output="restoring packages...
$RUN_BUILD_TIMEOUT_MARKER"
acquire_lock_calls_file="$(mktemp)"
probe_calls_file="$(mktemp)"
ssh_exec() { return 0; }
ssh_exec_script() { echo "$build_timeout_output"; return "$RUN_BUILD_TIMEOUT_EXIT_CODE"; }
ssh_send_archive() { cat >/dev/null; return 0; }
lock_read() { echo "LOCK_ABSENT"; }
run_cleanup_old_folders() { return 0; }
acquire_lock() { echo x >> "$acquire_lock_calls_file"; return 0; }
release_lock() { return 0; }
run_probe() { echo x >> "$probe_calls_file"; echo "READY=true
RESOLUTION=1920x1080"; }

out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
status=$?
exit_code_file_content="$(cat "$tmp_repo/evidence"/*/exit-code 2>/dev/null)"
rm -rf "$tmp_repo/evidence"
assert_eq "4" "$status" "cmd_run exits 4 when the build step times out"
assert_eq "exit-code: 4" "$exit_code_file_content" "the exit-code evidence file records 4 for a build timeout"
assert_contains "$out" "did not finish" "cmd_run's message says the build did not finish in time"
assert_eq "0" "$(wc -l < "$acquire_lock_calls_file" | tr -d ' ')" "a build timeout never acquires the lock"
assert_eq "0" "$(wc -l < "$probe_calls_file" | tr -d ' ')" "a build timeout never runs the Readiness check"
rm -f "$acquire_lock_calls_file" "$probe_calls_file"

# --- Ticket #50 regression guard: an ordinary build failure (nonzero exit,
# no timeout marker) still maps to exit 2, unchanged by the above. ---

ssh_exec() { return 0; }
ssh_exec_script() { echo "error MSB1234: something"; return 1; }
ssh_send_archive() { cat >/dev/null; return 0; }
lock_read() { echo "LOCK_ABSENT"; }
run_cleanup_old_folders() { return 0; }
out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
status=$?
rm -rf "$tmp_repo/evidence"
assert_eq "2" "$status" "an ordinary build failure (no timeout marker) still exits 2"
assert_contains "$out" "Build failed" "cmd_run's message still says the build failed, not that it timed out"

# --- Ticket #50: a full pass releases the lock twice, safely -- once
# explicitly right after the test step (promptness: a waiting run should not
# sit through evidence copy-back), once more via the EXIT trap (a harmless
# no-op repeat). This is the one test in this file that reaches past the
# scheduled-task wait loop, so every remaining Target-touching primitive is
# faked: remote_path_exists reports the exit-code file present immediately
# (no real 3-second polling), remote_read_file supplies a passing exit code,
# and scp_fetch_evidence (used by _run_collect_evidence) is a no-op.

release_calls_file="$(mktemp)"
ssh_exec() { return 0; }
ssh_exec_script() { echo "build ok"; return 0; }
ssh_send_archive() { cat >/dev/null; return 0; }
ssh_write_remote_file() { return 0; }
lock_read() { echo "LOCK_ABSENT"; }
run_cleanup_old_folders() { return 0; }
acquire_lock() { return 0; }
release_lock() { echo x >> "$release_calls_file"; return 0; }
run_probe() { echo "READY=true
RESOLUTION=1920x1080"; }
remote_path_exists() { return 0; }
remote_read_file() { echo "0"; }
scp_fetch_evidence() { return 0; }

out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "" "$tmp_repo" ) 2>&1)"
status=$?
rm -rf "$tmp_repo/evidence"
assert_eq "0" "$status" "cmd_run exits 0 on a full pass, past the scheduled-task wait loop"
assert_eq "2" "$(wc -l < "$release_calls_file" | tr -d ' ')" "a full pass releases the lock twice (the explicit call, then the EXIT trap's harmless repeat)"
assert_not_contains "$out" "unbound variable" "the EXIT trap never raises an unbound-variable error on the success path either"
rm -f "$release_calls_file"

# --- Ticket #50: a malformed --wait is rejected before anything is touched -

ssh_exec() { echo "ssh_exec must not be called for a malformed --wait" >&2; return 99; }
out="$(cd "$tmp_repo" && ( cmd_run "ssh://agent@unreachable-or-fake-host" "" "abc" "$tmp_repo" ) 2>&1)"
status=$?
rm -rf "$tmp_repo/evidence"
assert_eq "5" "$status" "cmd_run exits 5 for a malformed --wait"
assert_contains "$out" "--wait" "cmd_run's malformed --wait message names --wait"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
