#!/usr/bin/env bash
# Unit tests for cmd_run's local-mode branching (ticket #45), with
# run_local_build and run_local_test faked out the same way run_probe is
# faked for ssh:// mode in run_cmd_test.sh -- no dotnet, no Desktop session
# and no schtasks reachable from here. This covers: local mode skips the
# dirty-tree/unpushed-commit preconditions (the Spec: local mode "tests the
# caller's checkout as it is, uncommitted changes included"), never touches
# schtasks, and maps a build failure, a test failure, a test timeout and a
# test pass to exit 2/1/4/0 with the matching evidence files.
#
# The real dotnet build and the real Click test run (which needs a Windows
# Desktop session) are demonstrated by hand on the hosted runner and the
# Target; see the ticket's report and the workflow run it links.
# Run with:
#   bash tests/clicktest/run_local_cmd_test.sh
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

# --- A throwaway repo that is both dirty and unpushed, so these tests also
# prove local mode runs anyway (unlike ssh:// mode, which would reject it).
tmp_repo="$(mktemp -d)"
cleanup_tmp() { rm -rf "$tmp_repo"; }
trap cleanup_tmp EXIT

git init -q "$tmp_repo"
git -C "$tmp_repo" config user.email "test@example.com"
git -C "$tmp_repo" config user.name "Test"
echo "one" > "$tmp_repo/file.txt"
git -C "$tmp_repo" add file.txt
git -C "$tmp_repo" commit -q -m "first, never pushed anywhere"
echo "dirty" >> "$tmp_repo/file.txt"

# ssh_exec/ssh_exec_script must never be reached by any of these fakes: local
# mode's build and test steps go through run_local_build/run_local_test
# directly, not through the ssh-or-local dispatcher those share with
# check.sh. If a test below ever calls through to the real ones, this fails
# loudly instead of hanging on a real ssh/pwsh call.
ssh_exec() { echo "ssh_exec must not be called in local mode: $*" >&2; return 99; }
ssh_exec_script() { echo "ssh_exec_script must not be called in local mode: $*" >&2; return 99; }

run_cmd_run_local_with_fakes() {
  # $1: run_local_build's fake body, $2: run_local_test's fake body (both
  # eval'd as a function definition).
  eval "run_local_build() { $1 ; }"
  eval "run_local_test() { $2 ; }"
  local out status
  out="$(cmd_run "local" "" "" "$tmp_repo" 2>&1)"
  status=$?
  rm -rf "$tmp_repo/evidence"
  printf '%s\n%s' "$status" "$out"
}

# --- Every case below must reach the build step at all: that alone proves
# local mode skipped the dirty-tree/unpushed-commit checks ssh:// mode has.

# --- Build failure ---

result="$(run_cmd_run_local_with_fakes 'echo "restore failed"; return 2' 'echo "should not run"; return 0')"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "2" "$status" "cmd_run --target local exits 2 when the build fails"
assert_not_contains "$output" "dirty" "cmd_run --target local does not reject a dirty working tree"
assert_not_contains "$output" "not pushed" "cmd_run --target local does not reject an unpushed commit"
assert_contains "$output" "Evidence: evidence/" "cmd_run --target local still ends with the Evidence line on a build failure"

# --- Test failure ---

result="$(run_cmd_run_local_with_fakes 'echo "build ok"; return 0' 'echo "one test failed" > "$5"; return 1')"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "1" "$status" "cmd_run --target local exits 1 when a Click test fails"
assert_contains "$output" "Evidence: evidence/" "cmd_run --target local names the Evidence folder on a test failure"

# --- Timeout (run_local_test returns 124, the timeout(1) convention) ---

result="$(run_cmd_run_local_with_fakes 'echo "build ok"; return 0' 'echo "timed out" > "$5"; return 124')"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "4" "$status" "cmd_run --target local exits 4 on a test timeout"
assert_contains "$output" "Timed out" "cmd_run --target local's message says it timed out"

# --- Pass ---

result="$(run_cmd_run_local_with_fakes 'echo "build ok"; return 0' 'echo "all green" > "$5"; return 0')"
status="$(head -1 <<< "$result")"
output="$(tail -n +2 <<< "$result")"
assert_eq "0" "$status" "cmd_run --target local exits 0 when every Click test passes"
assert_contains "$output" "Evidence: evidence/" "cmd_run --target local names the Evidence folder on success"

# --- Evidence files on disk (re-run once more, keeping the evidence dir this time) ---

eval 'run_local_build() { echo "build ok"; return 0; }'
eval 'run_local_test() { echo "all green" > "$5"; return 0; }'
out="$(cmd_run "local" "" "" "$tmp_repo" 2>&1)"
run_dir="$(find "$tmp_repo/evidence" -mindepth 1 -maxdepth 1 -type d | head -1)"
tests_run=$((tests_run + 1))
if [[ -n "$run_dir" && -f "$run_dir/exit-code" && -f "$run_dir/build-output.log" ]]; then
  echo "PASS: cmd_run --target local writes exit-code and build-output.log into evidence/<run-id>/"
else
  echo "FAIL: expected evidence/<run-id>/exit-code and build-output.log under $tmp_repo/evidence"
  failures=$((failures + 1))
fi
assert_eq "exit-code: 0" "$(cat "$run_dir/exit-code" 2>/dev/null)" "the exit-code file records 0 on a pass"
rm -rf "$tmp_repo/evidence"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
