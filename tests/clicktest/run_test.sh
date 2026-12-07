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

# --- RUN_CLICKTESTS_PROJECT / run_wrapper.ps1 (ticket 47, found live: a
# solution-level `dotnet test` runs every test project in FrontDesk.sln as
# its own vstest invocation, each overwriting the same TRX file in the same
# --results-directory, so only the last project's results survive, silently,
# since "0 executed, 0 failed" still exits 0. The test step must target the
# Click test project directly -- these two checks lock that in: the rendered
# wrapper script names the project, not the solution, and the constant
# itself is not the solution file.) ---

assert_not_contains "$RUN_CLICKTESTS_PROJECT" "$RUN_SLN_NAME" \
  "RUN_CLICKTESTS_PROJECT is not RUN_SLN_NAME (the test step must not target the whole solution)"
assert_contains "$RUN_CLICKTESTS_PROJECT" ".csproj" \
  "RUN_CLICKTESTS_PROJECT names a single project file"

wrapper_rendered="$(render_template "$CLICKTEST_LIB_DIR/run_wrapper.ps1" \
  "PID_FILE=C:/pid.txt" "REMOTE_DIR=C:/remote" "EVIDENCE_DIR=C:/remote/evidence" \
  "PROJECT_PATH=$RUN_CLICKTESTS_PROJECT" "TEST_FILTER=$RUN_TEST_FILTER" "TRX_DIR=C:/remote/trx" \
  "OUTPUT_LOG=C:/remote/output.log" "EXITCODE_FILE=C:/remote/exitcode.txt")"
assert_contains "$wrapper_rendered" "dotnet test '$RUN_CLICKTESTS_PROJECT'" \
  "run_wrapper.ps1's dotnet test targets the Click test project directly"
assert_not_contains "$wrapper_rendered" "dotnet test '$RUN_SLN_NAME'" \
  "run_wrapper.ps1's dotnet test does not target the whole solution"

# --- What to build and test comes from clicktest.config; an environment
# variable of the same name wins over the file. ---

assert_eq 'FrontDesk.sln' "$RUN_SLN_NAME" "the build takes its solution from clicktest.config"
assert_eq 'tests/FrontDesk.ClickTests/FrontDesk.ClickTests.csproj' "$RUN_CLICKTESTS_PROJECT" \
  "the test step takes its project from clicktest.config"
assert_eq 'FullyQualifiedName~FrontDesk.ClickTests' "$RUN_TEST_FILTER" "the filter comes from clicktest.config"

config_file="$(mktemp)"
printf '%s\r\n' '# a comment' 'CLICKTEST_SOLUTION=Other.sln' 'CLICKTEST_FILTER=Name~Other' 'NOT_OURS=1' > "$config_file"
from_file="$(
  env -u CLICKTEST_SOLUTION -u CLICKTEST_PROJECT -u CLICKTEST_FILTER CLICKTEST_CONFIG="$config_file" CLICKTEST_FILTER='Name~Env' \
  bash -c 'source "$1/common.sh"; source "$1/check.sh"; source "$1/run.sh"; echo "$RUN_SLN_NAME|$RUN_CLICKTESTS_PROJECT|$RUN_TEST_FILTER|${NOT_OURS:-unset}"' _ "$CLICKTEST_LIB_DIR"
)"
rm -f "$config_file"
assert_eq 'Other.sln||Name~Env|unset' "$from_file" \
  "CLICKTEST_CONFIG names another file; the environment wins over it; other lines are ignored"

missing_config="$(
  env -u CLICKTEST_SOLUTION -u CLICKTEST_PROJECT -u CLICKTEST_FILTER CLICKTEST_CONFIG=/nonexistent CLICKTEST_TARGET=local \
  bash -c 'source "$1/common.sh"; source "$1/check.sh"; source "$1/run.sh"; cmd_run "" "" ""' _ "$CLICKTEST_LIB_DIR" 2>&1
  echo "exit=$?"
)"
assert_contains "$missing_config" "clicktest.config must name" "a run with nothing to build or test says what is missing"
assert_contains "$missing_config" "exit=5" "a run with nothing to build or test exits 5"

overridden="$(
  CLICKTEST_SOLUTION='tests/Other.ClickTests/Other.ClickTests.csproj' \
  CLICKTEST_PROJECT='tests/Other.ClickTests/Other.ClickTests.csproj' \
  CLICKTEST_FILTER='FullyQualifiedName~Other.ClickTests' \
  bash -c 'source "$1/common.sh"; source "$1/check.sh"; source "$1/run.sh"; echo "$RUN_SLN_NAME|$RUN_CLICKTESTS_PROJECT|$RUN_TEST_FILTER"' _ "$CLICKTEST_LIB_DIR"
)"
assert_eq 'tests/Other.ClickTests/Other.ClickTests.csproj|tests/Other.ClickTests/Other.ClickTests.csproj|FullyQualifiedName~Other.ClickTests' \
  "$overridden" "CLICKTEST_SOLUTION, CLICKTEST_PROJECT and CLICKTEST_FILTER override what is built and tested"

# --- Ticket #50: the build step's own timeout. Before this ticket, a stuck
# `dotnet restore`/`dotnet build` on the Target could hang a run forever --
# unlike the test step, the build step had no timeout of its own (found
# live while proving the queue; see docs/known-limitations.md and
# docs/adr/0007-queue-lock-and-isolation.md). run_build.ps1 now kills its own
# process tree and prints RUN_BUILD_TIMEOUT_MARKER, exiting
# RUN_BUILD_TIMEOUT_EXIT_CODE, on a timeout; build_timed_out is the pure
# function _run_ssh_mode uses to recognise that (checked two ways, so a
# layer between here and the Target that changed one signal without the
# other still gets caught) and map it to exit 4, the same code the test
# step's own timeout already uses. ---

tests_run=$((tests_run + 1))
if [[ "$RUN_BUILD_TIMEOUT_EXIT_CODE" -ne 0 ]]; then
  echo "PASS: RUN_BUILD_TIMEOUT_EXIT_CODE is not 0 (0 always means success)"
else
  echo "FAIL: RUN_BUILD_TIMEOUT_EXIT_CODE is not 0 (0 always means success)"
  failures=$((failures + 1))
fi

if build_timed_out "$RUN_BUILD_TIMEOUT_EXIT_CODE" "anything"; then
  echo "PASS: build_timed_out is true for the sentinel exit code alone"
else
  echo "FAIL: build_timed_out is true for the sentinel exit code alone"
  failures=$((failures + 1))
fi
tests_run=$((tests_run + 1))

if build_timed_out "1" "line one
$RUN_BUILD_TIMEOUT_MARKER
line two"; then
  echo "PASS: build_timed_out is true when the output carries the marker, even with a different exit code"
else
  echo "FAIL: build_timed_out is true when the output carries the marker, even with a different exit code"
  failures=$((failures + 1))
fi
tests_run=$((tests_run + 1))

if build_timed_out "1" "error MSB1234: something"; then
  echo "FAIL: build_timed_out is false for an ordinary build failure"
  failures=$((failures + 1))
else
  echo "PASS: build_timed_out is false for an ordinary build failure"
fi
tests_run=$((tests_run + 1))

if build_timed_out "0" "build succeeded"; then
  echo "FAIL: build_timed_out is false for a successful build"
  failures=$((failures + 1))
else
  echo "PASS: build_timed_out is false for a successful build"
fi
tests_run=$((tests_run + 1))

build_rendered="$(render_template "$CLICKTEST_LIB_DIR/run_build.ps1" \
  "REMOTE_DIR=C:/remote" "SLN_NAME=$RUN_SLN_NAME" "BUILD_TIMEOUT_SECONDS=600" \
  "BUILD_TIMEOUT_EXIT_CODE=$RUN_BUILD_TIMEOUT_EXIT_CODE" "BUILD_TIMEOUT_MARKER=$RUN_BUILD_TIMEOUT_MARKER")"
assert_contains "$build_rendered" "600" \
  "run_build.ps1 is rendered with the timeout in seconds"
assert_contains "$build_rendered" "$RUN_BUILD_TIMEOUT_MARKER" \
  "run_build.ps1 is rendered with the timeout marker it prints on a kill"
assert_contains "$build_rendered" "exit $RUN_BUILD_TIMEOUT_EXIT_CODE" \
  "run_build.ps1 is rendered with the sentinel exit code on a kill"
assert_contains "$build_rendered" "taskkill" \
  "run_build.ps1 kills the build's process tree, not just its own process, on a timeout"


# --- finish_run (ticket: review of Spec 40 -- the repeated "write exit-code
# file, message, echo Evidence:, exit N" block at every run-ending path, now
# one helper). Run in a subshell since it calls `exit`.

tmp_evidence="$(mktemp -d)"

out="$(finish_run 0 "$tmp_evidence" "run-1" 2>&1)"; status=$?
assert_eq "0" "$status" "finish_run exits with the code it is given"
assert_eq "exit-code: 0" "$(cat "$tmp_evidence/exit-code")" "finish_run writes 'exit-code: N' into EVIDENCE_DIR/exit-code by default"
assert_contains "$out" "Evidence: evidence/run-1" "finish_run prints the Evidence line naming the run id"

rm -f "$tmp_evidence/exit-code"
out="$(finish_run 3 "$tmp_evidence" "run-2" false 2>&1)"; status=$?
assert_eq "3" "$status" "finish_run exits with the code it is given, even when told to skip the exit-code file"
tests_run=$((tests_run + 1))
if [[ ! -e "$tmp_evidence/exit-code" ]]; then
  echo "PASS: finish_run with WRITE_EXIT_CODE_FILE=false does not write EVIDENCE_DIR/exit-code"
else
  echo "FAIL: finish_run with WRITE_EXIT_CODE_FILE=false wrote EVIDENCE_DIR/exit-code anyway"
  failures=$((failures + 1))
fi
assert_contains "$out" "Evidence: evidence/run-2" "finish_run still prints the Evidence line when it skips the exit-code file"

rm -rf "$tmp_evidence"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
