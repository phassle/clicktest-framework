#!/usr/bin/env bash
# Unit tests for lib/clicktest/restore.sh's decision logic: move to console,
# re-check, reboot only if still failing (Spec issue #40 "The Target",
# ticket #26's decision; ticket #44), plus ticket #50's lock refusal
# ("clicktest restore refuses while a live lock is held, unless --force").
# run_probe, move_session_to_console, reboot_target and lock_read are all
# faked out here, the same way check_test.sh fakes run_probe -- no network
# and no Target. The real tscon/reboot calls and the live "after an RDP
# connect+disconnect" proof need a real Target; see
# docs/adr/0003-run-over-ssh.md's "pending live proof" section and the
# ticket's report. Run with:
#   bash tests/clicktest/restore_test.sh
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

# No test below wants cmd_restore to consult a real lock unless it says so:
# default lock_read to "no lock" so the existing move/reboot tests (written
# before ticket #50) keep exercising exactly the branch they always did.
lock_read() { echo "LOCK_ABSENT"; }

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

# cmd_restore always runs inside a command substitution below (to capture
# both its stdout and its exit code), which is a subshell: a plain bash
# variable incremented inside it is invisible once the substitution ends. So
# every call counter here is a file, counted with `wc -l`, not a variable.

# new_counter: an empty temp file, counted with count_of.
new_counter() { mktemp; }
# bump_counter FILE: appends one line, called from inside faked functions.
bump_counter() { echo x >> "$1"; }
# count_of FILE: how many times bump_counter has been called on FILE.
count_of() { wc -l < "$1" | tr -d ' '; }

# run_restore_with_fakes PROBE_BODY MOVE_COUNT_FILE REBOOT_COUNT_FILE [TARGET]
# Fakes run_probe (eval'd body, called once or twice per test) and counts
# calls to move_session_to_console / reboot_target via the two counter files
# named by $2 and $3 (see new_counter above).
run_restore_with_fakes() {
  local probe_body="$1" move_count_file="$2" reboot_count_file="$3" target="${4:-ssh://agent@host}"
  eval "run_probe() { $probe_body ; }"
  move_session_to_console() { bump_counter "$move_count_file"; return 0; }
  reboot_target() { bump_counter "$reboot_count_file"; return 0; }
  local out status
  out="$(cmd_restore "$target" 2>&1)"
  status=$?
  printf '%s\n%s' "$status" "$out"
}

# --- Already ready: nothing is touched -------------------------------------
# This is the path exercised live against the real, healthy Target (see the
# ticket's report): it must not call move_session_to_console or
# reboot_target at all.

move_count_file="$(new_counter)" reboot_count_file="$(new_counter)"
result="$(run_restore_with_fakes 'echo "READY=true
RESOLUTION=1920x1080"' "$move_count_file" "$reboot_count_file")"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "0" "$status" "cmd_restore exits 0 when the Target is already ready"
assert_contains "$output" "already ready" "cmd_restore says the Target is already ready"
assert_eq "0" "$(count_of "$move_count_file")" "cmd_restore does not move the session when already ready"
assert_eq "0" "$(count_of "$reboot_count_file")" "cmd_restore does not reboot when already ready"
rm -f "$move_count_file" "$reboot_count_file"

# --- Unreachable: nothing is touched ---------------------------------------

move_count_file="$(new_counter)" reboot_count_file="$(new_counter)"
result="$(run_restore_with_fakes 'return 255' "$move_count_file" "$reboot_count_file")"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "3" "$status" "cmd_restore exits 3 when the Target cannot be reached"
assert_contains "$output" "Could not reach" "cmd_restore names the unreachable Target"
assert_eq "0" "$(count_of "$move_count_file")" "cmd_restore does not attempt to move the session on an unreachable Target"
assert_eq "0" "$(count_of "$reboot_count_file")" "cmd_restore does not reboot an unreachable Target"
rm -f "$move_count_file" "$reboot_count_file"

# --- Not ready, then ready after moving to console: no reboot --------------
# This is the Spec's main case (ticket #26): "clicktest restore moves the
# session to the console, re-runs the Readiness check, and reboots the
# Target only if the check still fails." A disconnected session that
# reconnects onto the console is the path a real RDP connect+disconnect
# produces (see the ticket's written steps for a person to prove this live).

move_count_file="$(new_counter)" reboot_count_file="$(new_counter)" probe_count_file="$(new_counter)"
run_probe() {
  bump_counter "$probe_count_file"
  if [[ "$(count_of "$probe_count_file")" -eq 1 ]]; then
    echo "READY=false
RESOLUTION=1024x768
REASON=The Desktop session is disconnected (state: Disconnected). Reconnect it, then run 'clicktest check' again."
  else
    echo "READY=true
RESOLUTION=1024x768"
  fi
}
move_session_to_console() { bump_counter "$move_count_file"; return 0; }
reboot_target() { bump_counter "$reboot_count_file"; return 0; }
out="$(cmd_restore "ssh://agent@host" 2>&1)"; status=$?
assert_eq "0" "$status" "cmd_restore exits 0 when moving to the console fixes a disconnected session"
assert_contains "$out" "now ready" "cmd_restore reports the Target is now ready"
assert_eq "1" "$(count_of "$move_count_file")" "cmd_restore moves the session to the console exactly once"
assert_eq "0" "$(count_of "$reboot_count_file")" "cmd_restore does not reboot once the check passes again"
rm -f "$move_count_file" "$reboot_count_file" "$probe_count_file"

# --- Still not ready after moving to console: reboot -----------------------

move_count_file="$(new_counter)" reboot_count_file="$(new_counter)" probe_count_file="$(new_counter)"
run_probe() {
  bump_counter "$probe_count_file"
  echo "READY=false
RESOLUTION=1024x768
REASON=The Desktop session is disconnected (state: Disconnected). Reconnect it, then run 'clicktest check' again."
}
move_session_to_console() { bump_counter "$move_count_file"; return 0; }
reboot_target() { bump_counter "$reboot_count_file"; return 0; }
out="$(cmd_restore "ssh://agent@host" 2>&1)"; status=$?
assert_eq "3" "$status" "cmd_restore exits 3 when the check still fails after moving to the console"
assert_contains "$out" "Rebooting" "cmd_restore says it is rebooting"
assert_eq "1" "$(count_of "$move_count_file")" "cmd_restore still moves the session to the console before rebooting"
assert_eq "1" "$(count_of "$reboot_count_file")" "cmd_restore reboots exactly once when still not ready"
assert_eq "2" "$(count_of "$probe_count_file")" "cmd_restore re-runs the Readiness check exactly once after moving to the console"
rm -f "$move_count_file" "$reboot_count_file" "$probe_count_file"

# --- Call-shape errors: no Target is touched --------------------------------

out="$(cmd_restore "local" 2>&1)"; status=$?
assert_eq "5" "$status" "cmd_restore exits 5 for --target local (no Remote Desktop session to restore)"
assert_contains "$out" "local" "cmd_restore's local-target message names 'local'"

out="$(cmd_restore "not-a-valid-address" 2>&1)"; status=$?
assert_eq "5" "$status" "cmd_restore exits 5 for a malformed address"
assert_contains "$out" "Malformed" "cmd_restore says the address is malformed"

# --- Ticket #50: refuses while a live lock is held, names the holder -------
# run_probe is faked here too purely to detect whether cmd_restore ever got
# past the lock check to probe the Target at all; it must not.

probe_count_file="$(new_counter)"
lock_read() {
  format_lock_record "run-9" "other@host" "$(date -u +%s)" "600"
}
run_probe() { bump_counter "$probe_count_file"; echo "READY=true
RESOLUTION=1920x1080"; }
out="$(cmd_restore "ssh://agent@host" 2>&1)"; status=$?
assert_eq "6" "$status" "cmd_restore exits 6 when a live lock is held"
assert_contains "$out" "other@host (run run-9)" "cmd_restore names the lock's holder"
assert_contains "$out" "--force" "cmd_restore's refusal mentions --force"
assert_eq "0" "$(count_of "$probe_count_file")" "cmd_restore never probes the Target when it refuses for a live lock"
rm -f "$probe_count_file"

# --- Ticket #50: --force overrides a live lock ------------------------------

probe_count_file="$(new_counter)"
lock_read() {
  format_lock_record "run-9" "other@host" "$(date -u +%s)" "600"
}
run_probe() { bump_counter "$probe_count_file"; echo "READY=true
RESOLUTION=1920x1080"; }
out="$(cmd_restore "ssh://agent@host" "true" 2>&1)"; status=$?
assert_eq "0" "$status" "cmd_restore --force proceeds past a live lock"
assert_contains "$out" "already ready" "cmd_restore --force still runs the Readiness check normally once past the lock"
assert_eq "1" "$(count_of "$probe_count_file")" "cmd_restore --force does probe the Target"
rm -f "$probe_count_file"

# --- Ticket #50: a stale lock does not trigger the refusal, with or without
# --force -- there is no live run to disturb.

probe_count_file="$(new_counter)"
lock_read() {
  # Recorded 10000 seconds ago with a 60s timeout: long past stale
  # (timeout + 2 minutes).
  format_lock_record "run-9" "other@host" "$(( $(date -u +%s) - 10000 ))" "60"
}
run_probe() { bump_counter "$probe_count_file"; echo "READY=true
RESOLUTION=1920x1080"; }
out="$(cmd_restore "ssh://agent@host" 2>&1)"; status=$?
assert_eq "0" "$status" "cmd_restore proceeds (without --force) when the held lock is stale"
assert_eq "1" "$(count_of "$probe_count_file")" "cmd_restore probes the Target when the lock is merely stale"
rm -f "$probe_count_file"
lock_read() { echo "LOCK_ABSENT"; }

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
