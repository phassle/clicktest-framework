#!/usr/bin/env bash
# Unit tests for the cmd_explore_* functions' own branching (argument
# validation, the "no app is running" message, local-vs-ssh:// dispatch),
# with every Target-touching function faked out -- the same way
# tests/clicktest/run_cmd_test.sh exercises cmd_run with run_probe faked.
# These functions use `exit` for their own outcome (matching cmd_run and
# cmd_check), so every call below runs inside a subshell. Run with:
#   bash tests/clicktest/explore_cmd_test.sh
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

tmp_repo="$(mktemp -d)"
cleanup_tmp() { rm -rf "$tmp_repo" "${build_calls_file:-}" "${archive_calls_file:-}" "${kill_calls_file:-}"; }
trap cleanup_tmp EXIT

# A fake run_local_build/ssh_send_archive/ssh_exec_script etc. so no cmd_*
# function below ever needs a real Target or a real .NET SDK.
run_local_build() { return 0; }
ssh_send_archive() { cat >/dev/null; return 0; }
ssh_exec_script() { return 0; }
ssh_exec() { return 0; }
run_in_desktop_session() { return 0; }
remote_read_file() { echo "9040"; }
scp_fetch_evidence() { return 0; }

# --- cmd_explore_app_start: argument validation ----------------------------

out="$( (cmd_explore_app_start "ssh://bad address" "fixtures/front-desk/front-desk.db" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_app_start rejects a malformed Target address"
assert_contains "$out" "Malformed Target" "cmd_explore_app_start names the malformed address"

out="$( (cmd_explore_app_start "local" "" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_app_start requires --database"

out="$( (cmd_explore_app_start "local" "fixtures/front-desk/front-desk.db" "15 Jan 2026" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_app_start rejects a malformed --today"

# --- cmd_explore_app_start: local mode calls run_local_build, not ssh ------

mkdir -p "$tmp_repo/fixtures/front-desk"
echo "fixture" > "$tmp_repo/fixtures/front-desk/front-desk.db"

# cmd_explore_app_start exits (it uses `exit`, matching cmd_run/cmd_check),
# so every call above runs inside a subshell; an in-memory counter a faked
# function increments would be lost when that subshell exits, so these
# counters are files instead (the same technique run_cmd_test.sh uses for
# move_calls/reboot_calls).
build_calls_file="$(mktemp)"
run_local_build() { echo x >> "$build_calls_file"; return 0; }
out="$( (cmd_explore_app_start "local" "fixtures/front-desk/front-desk.db" "2026-01-15" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "0" "$status" "cmd_explore_app_start succeeds in local mode with every Target-touching call faked"
assert_eq "1" "$(wc -l < "$build_calls_file" | tr -d ' ')" "cmd_explore_app_start's local mode builds with run_local_build"
assert_contains "$out" "Started: process 9040" "cmd_explore_app_start reports the started process id"
rm -rf "$tmp_repo/.clicktest-explore"

# --- cmd_explore_app_start: ssh:// mode sends the working tree, not git ----

archive_calls_file="$(mktemp)"
ssh_send_archive() { echo x >> "$archive_calls_file"; cat >/dev/null; return 0; }
out="$( (cmd_explore_app_start "ssh://agent@host" "fixtures/front-desk/front-desk.db" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "0" "$status" "cmd_explore_app_start succeeds in ssh:// mode with every Target-touching call faked"
assert_eq "1" "$(wc -l < "$archive_calls_file" | tr -d ' ')" "cmd_explore_app_start's ssh:// mode sends the working tree with ssh_send_archive"
rm -rf "$tmp_repo/.clicktest-explore"

# --- cmd_explore_app_start: a build failure is exit 2 ----------------------

run_local_build() { return 1; }
out="$( (cmd_explore_app_start "local" "fixtures/front-desk/front-desk.db" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "2" "$status" "cmd_explore_app_start exits 2 when the build fails"
run_local_build() { return 0; }
rm -rf "$tmp_repo/.clicktest-explore"

# --- cmd_explore_app_stop: no state file yet -------------------------------

out="$( (cmd_explore_app_stop "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_app_stop exits 5 when no app is running"
assert_contains "$out" "No app is running" "cmd_explore_app_stop names the missing session"

# --- cmd_explore_app_stop: a running session is ended and cleaned up ------

write_explore_state "$(explore_state_path "$tmp_repo")" "explore-abcd1234" "ssh://agent@host" "C:/clicktest/explore/explore-abcd1234" "9040"
kill_calls_file="$(mktemp)"
ssh_exec() {
  local target="$1" command="$2"
  case "$command" in
    *"taskkill"*) echo x >> "$kill_calls_file" ;;
  esac
  return 0
}
out="$( (cmd_explore_app_stop "$tmp_repo") 2>&1 )"
status=$?
assert_eq "0" "$status" "cmd_explore_app_stop succeeds for a recorded session"
assert_eq "1" "$(wc -l < "$kill_calls_file" | tr -d ' ')" "cmd_explore_app_stop ends the recorded process with taskkill"
tests_run=$((tests_run + 1))
if [[ -f "$(explore_state_path "$tmp_repo")" ]]; then
  echo "FAIL: cmd_explore_app_stop removes the local state file"
  failures=$((failures + 1))
else
  echo "PASS: cmd_explore_app_stop removes the local state file"
fi
ssh_exec() { return 0; }

# --- cmd_explore_screenshot / cmd_explore_tree / cmd_explore_act: no app ---

out="$( (cmd_explore_screenshot "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_screenshot exits 5 when no app is running"

out="$( (cmd_explore_tree "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_tree exits 5 when no app is running"

out="$( (cmd_explore_act "SearchTextBox" "type" "lind" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_act exits 5 when no app is running"

# --- cmd_explore_act: argument validation ----------------------------------

write_explore_state "$(explore_state_path "$tmp_repo")" "explore-abcd1234" "local" "$tmp_repo/.clicktest-explore/explore-abcd1234" "9040"

out="$( (cmd_explore_act "" "click" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_act requires an AutomationId"

out="$( (cmd_explore_act "SearchButton" "hover" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_act rejects an unsupported action"

out="$( (cmd_explore_act "SearchTextBox" "type" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "5" "$status" "cmd_explore_act requires --text for the type action"

# --- cmd_explore_act: a click succeeds once a session is recorded ---------

remote_read_file() { echo "OK"; }
out="$( (cmd_explore_act "SearchButton" "click" "" "$tmp_repo") 2>&1 )"
status=$?
assert_eq "0" "$status" "cmd_explore_act succeeds for a recorded session"
assert_contains "$out" "OK" "cmd_explore_act prints the action's result"

if [[ "$failures" -eq 0 ]]; then
  echo "All $tests_run assertions passed."
else
  echo "$failures of $tests_run assertions failed."
fi
exit "$failures"
