#!/usr/bin/env bash
# Unit tests for lib/clicktest/run.sh's pure helpers: run id generation,
# --timeout validation, the dirty-tree/unpushed-commit preconditions, the
# schtasks command line it builds, and template rendering. None of these
# touch ssh or a Target; cmd_run's own branching (readiness/build/test/
# timeout) is covered separately in run_cmd_test.sh with run_probe/ssh_exec
# faked out, the same way tests/clicktest/check_test.sh fakes run_probe.
# Run with:
#   bash tests/clicktest/run_test.sh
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

# --- generate_run_id ---

result="$(generate_run_id "abc1234" "20260115T090000Z" "wxyz")"
assert_eq "20260115T090000Z-abc1234-wxyz" "$result" "generate_run_id joins timestamp, short sha and random suffix with dashes"

result="$(generate_run_id "abc1234")"
tests_run=$((tests_run + 1))
if [[ "$result" =~ ^[0-9]{8}T[0-9]{6}Z-abc1234-[a-z0-9]{4}$ ]]; then
  echo "PASS: generate_run_id defaults to a real UTC timestamp and a 4-char random suffix"
else
  echo "FAIL: generate_run_id's default shape is wrong: '$result'"
  failures=$((failures + 1))
fi

result1="$(generate_run_id "abc1234")"
result2="$(generate_run_id "abc1234")"
tests_run=$((tests_run + 1))
if [[ "$result1" != "$result2" ]]; then
  echo "PASS: two calls to generate_run_id in the same second still differ (the random suffix)"
else
  echo "FAIL: generate_run_id produced the same id twice: $result1"
  failures=$((failures + 1))
fi

# --- validate_timeout_seconds ---

assert_true 'validate_timeout_seconds "600"' "validate_timeout_seconds accepts 600"
assert_true 'validate_timeout_seconds "1"' "validate_timeout_seconds accepts 1"
assert_false 'validate_timeout_seconds "0"' "validate_timeout_seconds rejects 0"
assert_false 'validate_timeout_seconds "-5"' "validate_timeout_seconds rejects a negative number"
assert_false 'validate_timeout_seconds "abc"' "validate_timeout_seconds rejects non-numeric input"
assert_false 'validate_timeout_seconds "10.5"' "validate_timeout_seconds rejects a fraction"
assert_false 'validate_timeout_seconds ""' "validate_timeout_seconds rejects an empty string"

# --- git_tree_is_dirty / git_commit_is_pushed (against a throwaway repo) ---

tmp_repo="$(mktemp -d)"
tmp_remote="$(mktemp -d)"
trap 'rm -rf "$tmp_repo" "$tmp_remote"' EXIT

git init -q --bare "$tmp_remote"
git init -q "$tmp_repo"
git -C "$tmp_repo" config user.email "test@example.com"
git -C "$tmp_repo" config user.name "Test"
git -C "$tmp_repo" remote add origin "$tmp_remote"
echo "one" > "$tmp_repo/file.txt"
git -C "$tmp_repo" add file.txt
git -C "$tmp_repo" commit -q -m "first"
git -C "$tmp_repo" push -q origin HEAD:refs/heads/main

assert_false 'git_tree_is_dirty "$tmp_repo"' "git_tree_is_dirty is false on a clean, committed tree"

first_commit="$(git -C "$tmp_repo" rev-parse HEAD)"
assert_true 'git_commit_is_pushed "$first_commit" "$tmp_repo"' "git_commit_is_pushed is true once the commit is on origin"

echo "two" >> "$tmp_repo/file.txt"
assert_true 'git_tree_is_dirty "$tmp_repo"' "git_tree_is_dirty is true with an uncommitted tracked change"

git -C "$tmp_repo" checkout -q -- file.txt
echo "untracked" > "$tmp_repo/new-file.txt"
assert_true 'git_tree_is_dirty "$tmp_repo"' "git_tree_is_dirty is true with only an untracked file"
rm -f "$tmp_repo/new-file.txt"

git -C "$tmp_repo" commit -q --allow-empty -m "second, not pushed"
second_commit="$(git -C "$tmp_repo" rev-parse HEAD)"
assert_false 'git_commit_is_pushed "$second_commit" "$tmp_repo"' "git_commit_is_pushed is false for a commit only on a local branch"

# --- resolve_commit_short (ticket #45: local mode's run id still carries a
# commit, but must not fail the whole run just because REPO_DIR has no git
# history -- local mode tests the checkout as it is).

result="$(resolve_commit_short "$tmp_repo")"
expected_short="$(git -C "$tmp_repo" rev-parse --short HEAD)"
assert_eq "$expected_short" "$result" "resolve_commit_short returns HEAD's short sha for a real git repo"

tmp_nogit="$(mktemp -d)"
result="$(resolve_commit_short "$tmp_nogit")"
assert_eq "nogit" "$result" "resolve_commit_short falls back to 'nogit' when REPO_DIR is not a git repository"
rm -rf "$tmp_nogit"

# --- schtasks_create_command ---

cmd="$(schtasks_create_command "clicktest-demo" "C:/clicktest/runs/demo/wrapper.ps1")"
assert_contains "$cmd" "/it" "schtasks_create_command asks for the Interactive-only logon type"
assert_contains "$cmd" "clicktest-demo" "schtasks_create_command names the task"
assert_contains "$cmd" "wrapper.ps1" "schtasks_create_command points at the wrapper script"
assert_not_contains "$cmd" "/RL" "schtasks_create_command does not request an elevated run level"
assert_not_contains "$cmd" " /ru " "schtasks_create_command does not force a specific run-as user (it runs as whoever created it)"

# --- task_name_for_run / shot_task_name_for_run ---

assert_eq "clicktest-run-42" "$(task_name_for_run "run-42")" "task_name_for_run is namespaced and includes the run id"
assert_eq "clicktest-run-42-shot" "$(shot_task_name_for_run "run-42")" "shot_task_name_for_run is distinct from the test task"

# --- render_template ---

tmp_template="$(mktemp)"
printf 'Set-Location %s\nWrite-Output "%s"\n' "{{DIR}}" "{{MSG}}" > "$tmp_template"
rendered="$(render_template "$tmp_template" "DIR=C:/foo" "MSG=hello")"
assert_contains "$rendered" "C:/foo" "render_template substitutes a token"
assert_contains "$rendered" "hello" "render_template substitutes a second token"
assert_not_contains "$rendered" "{{" "render_template leaves no placeholder markers once every token is given"

tests_run=$((tests_run + 1))
if render_template "$tmp_template" "DIR=C:/foo" >/dev/null 2>&1; then
  echo "FAIL: render_template should fail when a placeholder is left unresolved"
  failures=$((failures + 1))
else
  echo "PASS: render_template fails loudly on an unresolved placeholder, instead of sending it to the Target"
fi
rm -f "$tmp_template"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
