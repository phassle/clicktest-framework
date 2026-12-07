#!/usr/bin/env bash
# Black-box tests for ./clicktest and lib/clicktest/client.sh: where the
# engine runs and what is sent to it. ./clicktest runs from a
# copy in a temporary git repo with a local origin. powershell, pwsh, ssh and
# scp are fakes that log their arguments. Run with:
#   bash tests/clicktest/client_test.sh
# SC2016: the bash -c checks expand $1 in the inner shell.
# shellcheck disable=SC2016
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source_root="$(cd "$here/../.." && pwd)"

failures=0
tests_run=0

check() {
  local message="$1"
  shift
  tests_run=$((tests_run + 1))
  if "$@"; then
    echo "PASS: $message"
  else
    echo "FAIL: $message"
    failures=$((failures + 1))
  fi
}

contains() { [[ "$1" == *"$2"* ]]; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# --- A clean, pushed checkout with ./clicktest in it.
mkdir -p "$tmp/repo" "$tmp/bin" "$tmp/pwsh-only"
cp -R "$source_root/clicktest" "$source_root/clicktest.config" "$source_root/.gitignore" "$source_root/lib" "$tmp/repo/"
repo="$(cd "$tmp/repo" && pwd)"
git init -q --bare "$tmp/origin.git"
(
  cd "$repo" &&
    git init -q -b main &&
    git config user.email test@example.com && git config user.name test &&
    git add -A && git commit -q -m init &&
    git remote add origin "$tmp/origin.git" && git push -q origin main 2>/dev/null
)

# --- Fakes. Each logs one line of arguments to $tmp/calls.log.
# powershell: with FAKE_TRX, a run leaves a test report in its Evidence.
cat > "$tmp/bin/powershell" <<'EOF'
#!/usr/bin/env bash
echo "powershell $*" >> "$FAKE_LOG"
if [[ -n "${FAKE_TRX:-}" && "$*" == *" run "* ]]; then
  args=("$@")
  for ((i = 0; i < ${#args[@]}; i++)); do
    case "${args[i]}" in
      -SourceDir) source_dir="${args[i + 1]}" ;;
      -RunId) run_id="${args[i + 1]}" ;;
    esac
  done
  mkdir -p "$source_dir/evidence/$run_id" && touch "$source_dir/evidence/$run_id/test-results.trx"
fi
exit "${FAKE_PS_EXIT:-0}"
EOF
cat > "$tmp/pwsh-only/pwsh" <<'EOF'
#!/usr/bin/env bash
echo "pwsh $*" >> "$FAKE_LOG"
exit 0
EOF
# ssh: swallows an archive, plays the engine, else answers FAKE_SSH_EXIT.
cat > "$tmp/bin/ssh" <<'EOF'
#!/usr/bin/env bash
echo "ssh $*" >> "$FAKE_LOG"
[[ -n "${FAKE_SSH_EXIT:-}" ]] && exit "$FAKE_SSH_EXIT"
case "$*" in
  *"tar -xf"*) cat > "${FAKE_ARCHIVE:-/dev/null}" ;;
  *"Clicktest.ps1' stop"*) exit 0 ;;
  *"Clicktest.ps1' run"*)
    # FAKE_INTERRUPT: the caller presses Ctrl-C during the run.
    if [[ -n "${FAKE_INTERRUPT:-}" ]]; then kill -INT "$PPID"; exit 130; fi
    exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *"Clicktest.ps1' explore"*"-Action start"*)
    echo "Copy: C:/clicktest/explore/x/explore-copies/fixtures/app.db"
    echo "Started: process 4242 on 'ssh://agent@host', working directory somewhere."; exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *"Clicktest.ps1' explore"*"-Action act"*) echo "OK"; exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *"Clicktest.ps1' explore"*) exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *Clicktest.ps1*) exit "${FAKE_ENGINE_EXIT:-0}" ;;
esac
exit 0
EOF
# scp REMOTE_DIR LOCAL_DIR/: creates LOCAL_DIR/<basename of REMOTE_DIR>.
cat > "$tmp/bin/scp" <<'EOF'
#!/usr/bin/env bash
echo "scp $*" >> "$FAKE_LOG"
args=("$@")
remote="${args[${#args[@]}-2]}"
dest="${args[${#args[@]}-1]}"
mkdir -p "$dest/$(basename "$remote")" && touch "$dest/$(basename "$remote")/output.log"
[[ -n "${FAKE_TRX:-}" ]] && touch "$dest/$(basename "$remote")/test-results.trx"
exit 0
EOF
# gh: names the repo, or fails with FAKE_GH_EXIT.
cat > "$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$FAKE_LOG"
if [[ -n "${FAKE_GH_EXIT:-}" ]]; then echo "To get started with the CLI, please run: gh auth login" >&2; exit "$FAKE_GH_EXIT"; fi
echo "owner/name"
EOF
# dotnet: plays PrComment --page-only: writes evidence.html into
# --evidence-dir, or fails with FAKE_DOTNET_EXIT.
cat > "$tmp/bin/dotnet" <<'EOF'
#!/usr/bin/env bash
echo "dotnet $*" >> "$FAKE_LOG"
if [[ -n "${FAKE_DOTNET_EXIT:-}" ]]; then echo "Issue #999 does not exist in owner/name."; exit "$FAKE_DOTNET_EXIT"; fi
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  [[ "${args[i]}" == --evidence-dir ]] && dir="${args[i + 1]}"
done
echo "<html></html>" > "$dir/evidence.html"
echo "Wrote the evidence page: $dir/evidence.html"
EOF
chmod +x "$tmp/bin/"* "$tmp/pwsh-only/pwsh"

export FAKE_LOG="$tmp/calls.log"
original_path="$PATH"
export PATH="$tmp/bin:$PATH"
unset CLICKTEST_TARGET CLICKTEST_SOLUTION CLICKTEST_PROJECT CLICKTEST_FILTER CLICKTEST_CONFIG CLICKTEST_APP_ARGS

run_clicktest() {
  : > "$FAKE_LOG"
  out="$("$repo/clicktest" "$@" 2>&1)"
  status=$?
  calls="$(cat "$FAKE_LOG")"
}

# --- local
FAKE_PS_EXIT=4 run_clicktest run --target local --timeout 30 --wait 2
check "local run returns the engine's exit code" [ "$status" -eq 4 ]
check "local run calls Clicktest.ps1 run with the checkout and the options" \
  contains "$calls" "powershell -NoProfile -ExecutionPolicy Bypass -File $repo/lib/clicktest/win/Clicktest.ps1 run -SourceDir $repo -Target local -Timeout 30 -Wait 2"

run_clicktest check --target local
check "local check calls Clicktest.ps1 check" \
  contains "$calls" "-File $repo/lib/clicktest/win/Clicktest.ps1 check -Target local"
check "local check passes no run options" bash -c '[[ "$1" != *-Timeout* ]]' _ "$calls"

PATH="$tmp/pwsh-only:$original_path" run_clicktest check --target local
check "local uses pwsh when powershell is absent" contains "$calls" "pwsh -NoProfile -ExecutionPolicy Bypass -File"
check "and does not call powershell" bash -c '[[ "$1" != powershell* ]]' _ "$calls"

run_clicktest restore --target local
check "restore refuses a local Target" [ "$status" -eq 5 ]
check "with its own message" contains "$out" "a local one is the machine you are on"
check "and calls nothing" [ -z "$calls" ]

run_clicktest run --target nonsense
check "a malformed Target is refused before anything runs" [ "$status" -eq 5 ]
check "no fake was called for it" [ -z "$calls" ]

# --- Each run clears the previous Evidence: only folders named like a run id.
previous_evidence() {
  rm -rf "$repo/evidence"
  mkdir -p "$repo/evidence/20261207T101500Z-6c57b30-a3f9" "$repo/evidence/20261207T101600Z-nogit-zz09" \
    "$repo/evidence/notes" "$repo/evidence/20261207T101500Z-6c57b30-a3f9x"
  touch "$repo/evidence/20261207T101500Z-6c57b30-a3f9/output.log" "$repo/evidence/readme.txt" \
    "$repo/evidence/20261207T101700Z-1234abc-b2c3"
}
kept() { [ -e "$repo/evidence/$1" ]; }
gone() { [ ! -e "$repo/evidence/$1" ]; }

previous_evidence
run_clicktest run --target local
check "local run removes an earlier run's folder" gone 20261207T101500Z-6c57b30-a3f9
check "and one from a checkout without git history (nogit)" gone 20261207T101600Z-nogit-zz09
check "it keeps a folder whose name is not a run id" kept notes
check "and one that only starts like a run id" kept 20261207T101500Z-6c57b30-a3f9x
check "it keeps a file, even one named like a run id" kept 20261207T101700Z-1234abc-b2c3
check "and any other file" kept readme.txt

previous_evidence
FAKE_PS_EXIT=5 run_clicktest run --target local --timeout abc
check "a wrong call clears nothing" kept 20261207T101500Z-6c57b30-a3f9

# --- The evidence page: written on this side after the run, by PrComment.
local_run_id() { sed -n 's/.*Clicktest.ps1 run .*-RunId \([^ ]*\).*/\1/p' <<< "$calls" | head -1; }
second_last() { tail -2 <<< "$out" | head -1; }

FAKE_TRX=1 run_clicktest run --target local --spec 40
run_id="$(local_run_id)"
check "a local run gets its run id from the client" bash -c '[[ "$1" =~ ^[0-9]{8}T[0-9]{6}Z-[0-9a-f]+-[a-z0-9]{4}$ ]]' _ "$run_id"
check "it ends with the Evidence line" [ "$(tail -1 <<< "$out")" == "Evidence: evidence/$run_id" ]
check "the page's path is printed above it" [ "$(second_last)" == "Evidence page: evidence/$run_id/evidence.html" ]
check "the page is in the run's Evidence" [ -f "$repo/evidence/$run_id/evidence.html" ]
check "PrComment writes it for the Spec, page only" \
  contains "$calls" "dotnet run --project src/PrComment/PrComment.csproj --configuration Release -- --repo owner/name --spec 40 --page-only"
check "from the run's test report and Evidence" \
  contains "$calls" "--trx evidence/$run_id/test-results.trx --evidence-dir evidence/$run_id"
check "with the Click tests' folder from clicktest.config" contains "$calls" "--click-tests-dir tests/FrontDesk.ClickTests"
check "and the run named as an Inner loop run" contains "$calls" "--run-label Inner loop: $run_id on local"
check "a green run stays green" [ "$status" -eq 0 ]

FAKE_TRX=1 FAKE_PS_EXIT=1 run_clicktest run --target local --spec 40
check "a red run keeps its exit code, with a page" [ "$status" -eq 1 ]
check "and the page is written for it too" contains "$out" "Evidence page: evidence/"

FAKE_TRX=1 run_clicktest run --target local
check "no --spec: no page, the same exit code" [ "$status" -eq 0 ]
check "it says why in one line, above the Evidence line" \
  [ "$(second_last)" == "No evidence page: no Spec given. Pass --spec <n> to write evidence.html." ]
check "and calls neither gh nor dotnet" bash -c '[[ "$1" != *"gh "* && "$1" != *"dotnet "* ]]' _ "$calls"

FAKE_PS_EXIT=2 run_clicktest run --target local --spec 40
check "no test report: no page, the same exit code" [ "$status" -eq 2 ]
check "it says why" [ "$(second_last)" == "No evidence page: the run left no test report." ]

FAKE_TRX=1 FAKE_GH_EXIT=1 run_clicktest run --target local --spec 40
check "gh cannot name the repo: still green" [ "$status" -eq 0 ]
check "it says why in one line" \
  [ "$(second_last)" == "No evidence page: gh could not name this repo (To get started with the CLI, please run: gh auth login)." ]

FAKE_TRX=1 FAKE_DOTNET_EXIT=4 run_clicktest run --target local --spec 999
check "PrComment fails: still green" [ "$status" -eq 0 ]
check "it gives PrComment's last line" \
  [ "$(second_last)" == "No evidence page: PrComment exited 4 (Issue #999 does not exist in owner/name.)." ]
check "and the Evidence line is still last" bash -c '[[ "$1" == "Evidence: evidence/"* ]]' _ "$(tail -1 <<< "$out")"

FAKE_PS_EXIT=5 run_clicktest run --target local --spec 40
check "an engine's wrong call (exit 5) prints no Evidence line" bash -c '[[ "$1" != *"Evidence"* ]]' _ "$out"

run_clicktest run --target local --spec forty
check "a malformed --spec is a wrong call" [ "$status" -eq 5 ]
check "before anything runs" [ -z "$calls" ]

FAKE_TRX=1 run_clicktest run --target ssh://agent@host --spec 40
run_id="$(sed -n "s#.*-RunId '\\([^']*\\)'.*#\\1#p" <<< "$calls" | head -1)"
check "an ssh:// run writes the page on this side too" [ -f "$repo/evidence/$run_id/evidence.html" ]
check "after the Evidence is copied back" [ "$(second_last)" == "Evidence page: evidence/$run_id/evidence.html" ]
check "named with its Target" contains "$calls" "--run-label Inner loop: $run_id on ssh://agent@host"
check "the Spec is not sent to the Target" bash -c '[[ "$1" != *"ssh "*"-Spec"* ]]' _ "$calls"

# --- ssh:// run
rm -rf "$repo/evidence" && mkdir -p "$repo/evidence/20261207T101500Z-6c57b30-a3f9"
FAKE_ENGINE_EXIT=1 CLICKTEST_FILTER="it's" run_clicktest run --target ssh://agent@host --timeout 30
run_id="$(sed -n "s#.*-RunId '\\([^']*\\)'.*#\\1#p" <<< "$calls" | head -1)"
check "ssh:// run returns the engine's exit code" [ "$status" -eq 1 ]
check "the run id has the run id format" bash -c '[[ "$1" =~ ^[0-9]{8}T[0-9]{6}Z-[0-9a-f]+-[a-z0-9]{4}$ ]]' _ "$run_id"
check "the commit is extracted into the run folder" contains "$calls" "tar -xf - -C 'C:/clicktest/runs/$run_id/src'"
check "the engine runs from the sent source" \
  contains "$calls" "powershell -NoProfile -ExecutionPolicy Bypass -File 'C:/clicktest/runs/$run_id/src/lib/clicktest/win/Clicktest.ps1' run -SourceDir 'C:/clicktest/runs/$run_id/src'"
check "the Target and the options travel" contains "$calls" "-Target 'ssh://agent@host'"
check "--timeout travels" contains "$calls" "-Timeout 30"
check "an environment override travels, quoted" contains "$calls" "\$env:CLICKTEST_FILTER='it''s';"
check "the Evidence is copied back" contains "$calls" "scp -o BatchMode=yes -o ConnectTimeout=10 -P 22 -r agent@host:C:/clicktest/runs/$run_id/src/evidence/$run_id $repo/evidence/"
check "the Evidence lands in evidence/<run-id>" [ -f "$repo/evidence/$run_id/output.log" ]
check "the run folder is removed" contains "$calls" "Remove-Item -Recurse -Force 'C:/clicktest/runs/$run_id'"
check "the last line is the Evidence line, with the run id" [ "$(tail -1 <<< "$out")" == "Evidence: evidence/$run_id" ]
check "only this run's folder is left in evidence/" [ "$(ls "$repo/evidence")" == "$run_id" ]
check "a run that ends normally needs no stop" bash -c '[[ "$1" != *"Clicktest.ps1'"'"' stop"* ]]' _ "$calls"

FAKE_INTERRUPT=1 run_clicktest run --target ssh://agent@host
run_id="$(sed -n "s#.*-RunId '\\([^']*\\)'.*#\\1#p" <<< "$calls" | head -1)"
check "Ctrl-C during a run exits 130" [ "$status" -eq 130 ]
check "it stops the run on the Target" \
  contains "$calls" "-File 'C:/clicktest/runs/$run_id/src/lib/clicktest/win/Clicktest.ps1' stop -RunId '$run_id'"
check "and removes its run folder" contains "$(tail -1 <<< "$calls")" "Remove-Item -Recurse -Force 'C:/clicktest/runs/$run_id'"
check "it says what it does" contains "$out" "Interrupted: stopping run $run_id on the Target."

FAKE_SSH_EXIT=255 run_clicktest run --target ssh://agent@host
check "an unreachable Target is exit 3" [ "$status" -eq 3 ]
check "it says so" contains "$out" "Could not reach the Target"
evidence_line="$(tail -1 <<< "$out")"
check "and still ends with the Evidence line" bash -c '[[ "$1" =~ ^Evidence:\ evidence/[0-9]{8}T ]]' _ "$evidence_line"
check "with not-ready.txt in it" [ -f "$repo/${evidence_line#Evidence: }/not-ready.txt" ]

run_clicktest run --target ssh://agent@host --wait abc
check "a malformed --wait is refused before the Target is touched" [ "$status" -eq 5 ]
check "no ssh for it" [ -z "$calls" ]

touch "$repo/untracked.txt"
run_clicktest run --target ssh://agent@host
check "a dirty tree is exit 5" [ "$status" -eq 5 ]
check "no ssh for a dirty tree" [ -z "$calls" ]
rm "$repo/untracked.txt"

(cd "$repo" && git commit -q --allow-empty -m unpushed)
run_clicktest run --target ssh://agent@host
check "an unpushed commit is exit 5" [ "$status" -eq 5 ]
check "it says to push" contains "$out" "push it first"

# --- ssh:// check
FAKE_ENGINE_EXIT=3 run_clicktest check --target ssh://agent@host
check "ssh:// check returns the engine's exit code" [ "$status" -eq 3 ]
check "check sends the engine into a folder of its own" contains "$calls" "tar -xf - -C 'C:/clicktest/runs/engine-"
check "and runs Clicktest.ps1 check" contains "$calls" "/lib/clicktest/win/Clicktest.ps1' check -Target 'ssh://agent@host'"
check "check needs no pushed commit" [ "$status" -ne 5 ]

FAKE_SSH_EXIT=255 run_clicktest check --target ssh://agent@host
check "an unreachable Target fails check with 3" [ "$status" -eq 3 ]
check "and says so" contains "$out" "Could not reach the Target"

# --- ssh:// restore
FAKE_ENGINE_EXIT=0 run_clicktest restore --target ssh://agent@host
check "a ready Target restores with 0" [ "$status" -eq 0 ]
check "restore asks the engine" contains "$calls" "/lib/clicktest/win/Clicktest.ps1' restore -Target 'ssh://agent@host'"
check "without --force it passes none" bash -c '[[ "$1" != *"-Target '"'"'ssh://agent@host'"'"' -Force"* ]]' _ "$calls"
check "a ready Target is not rebooted" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"
check "and restore says there was nothing to do" contains "$out" "Nothing to restore"

FAKE_ENGINE_EXIT=3 run_clicktest restore --target ssh://agent@host
check "a Target a reboot cannot fix is 3" [ "$status" -eq 3 ]
check "it is not rebooted" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"
check "it is not called unreachable" bash -c '[[ "$1" != *"Could not reach"* ]]' _ "$out"

FAKE_ENGINE_EXIT=6 run_clicktest restore --target ssh://agent@host --force
check "a busy Target refuses with 6" [ "$status" -eq 6 ]
check "--force travels" contains "$calls" "restore -Target 'ssh://agent@host' -Force"
check "a busy Target is not rebooted" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"

run_clicktest restore --target ssh://agent@host --wait abc
check "a malformed --wait is refused" [ "$status" -eq 5 ]
check "before the Target is touched" [ -z "$calls" ]

FAKE_SSH_EXIT=255 run_clicktest restore --target ssh://agent@host
check "an unreachable Target fails restore with 3" [ "$status" -eq 3 ]
check "without a reboot" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"

# --- The reboot and the wait after it, with the clock, the sleep and the
# probes faked: SSH answers until DOWN_AT; from BACK_AT the Desktop session is
# back, and restore's decision is then AFTER: 0 ready, 3 not ready for a
# reason a reboot cannot fix.
reboot_and_wait() {
  local limit="$1"
  DOWN_AT="$2" BACK_AT="$3" AFTER="${4:-0}" bash -c '
    source "$1/lib/clicktest/client.sh"
    clock=0
    now() { echo "$clock"; }
    pause() { clock=$((clock + $1)); }
    ssh_answers() { ((clock < DOWN_AT)); }
    restore_once() {
      echo "restore_once $*" >> "$FAKE_LOG"
      if ((clock < BACK_AT)); then echo "  - The Desktop session is not logged on yet."; return 10; fi
      if ((AFTER == 3)); then echo "  - A Windows setup screen covers the desktop."; return 3; fi
      echo "Target is ready."; return 0
    }
    ssh_exec() { echo "ssh_exec $2" >> "$FAKE_LOG"; }
    reboot_and_wait ssh://agent@host "$2"
  ' _ "$source_root" "$limit" 2>&1
}

: > "$FAKE_LOG"
out="$(reboot_and_wait 600 20 200)"
status=$?
check "a Target that comes back ready is 0" [ "$status" -eq 0 ]
check "the reboot is issued" contains "$(cat "$FAKE_LOG")" "ssh_exec shutdown.exe /r /t 0 /f"
check "it waits for SSH to go away first" contains "$out" "The Target is restarting"
check "it shows progress with the reason" contains "$out" "not ready yet (The Desktop session is not logged on yet.)"
check "it reports the time to ready" contains "$out" "Target is ready after 200s"

out="$(reboot_and_wait 600 100000 300)"
check "a Target that never stops answering is waited for at most two minutes" contains "$out" "Target is ready after 300s"

out="$(reboot_and_wait 120 20 100000)"
status=$?
check "a Target that is not ready at the limit is 3" [ "$status" -eq 3 ]
check "it says so with the last reason" contains "$out" "still not ready after 125s:"
check "and the reason" contains "$out" "  - The Desktop session is not logged on yet."

: > "$FAKE_LOG"
out="$(reboot_and_wait 600 20 200 3)"
status=$?
check "a Target that comes back with a reason a reboot cannot fix is 3" [ "$status" -eq 3 ]
check "at once, without waiting for --wait" contains "$out" "after 200s"
check "it reports what is still not ready" contains "$out" "  - A Windows setup screen covers the desktop."
check "the wait asks restore's decision" contains "$(cat "$FAKE_LOG")" "restore_once ssh://agent@host"

# --- explore
state="$repo/.clicktest-explore/state"

run_clicktest explore
check "explore with no action is a wrong call" [ "$status" -eq 5 ]
check "it lists the actions" contains "$out" "clicktest explore act --id"

run_clicktest explore stop --target ssh://agent@host
check "stop takes no --target: it acts on what start recorded" [ "$status" -eq 5 ]
check "it says so" contains "$out" "Unknown argument for 'explore stop': --target"

run_clicktest explore stop
check "stop with nothing started is a wrong call" [ "$status" -eq 5 ]
check "it says to start first" contains "$out" "No app is running"

for option in --database --today; do
  run_clicktest explore start --target ssh://agent@host "$option" x
  check "start refuses an app's option, $option, before --" [ "$status" -eq 5 ]
  check "it points at -- and CLICKTEST_APP_ARGS" contains "$out" "The app's own arguments go after --, or in CLICKTEST_APP_ARGS in clicktest.config."
  check "before the Target is touched" [ -z "$calls" ]
done

# decode_app_args B64: the arguments the engine gets, one <arg> each.
decode_app_args() {
  local item
  while IFS= read -r -d '' item; do printf '<%s>' "$item"; done < <(printf '%s' "${1#b64:}" | base64 --decode)
}
app_args_sent() { sed -n "s/.*-AppArguments '\(b64:[A-Za-z0-9+\/=]*\)'.*/\1/p" <<< "$calls" | head -1; }

echo "not committed" > "$repo/uncommitted.txt"
FAKE_ARCHIVE="$tmp/sent.tar" run_clicktest explore start --target ssh://agent@host
explore_dir="$(sed -n 's/^REMOTE_DIR=//p' "$state" 2>/dev/null)"
check "start returns 0" [ "$status" -eq 0 ]
check "it prints the engine's Started line" contains "$out" "Started: process 4242"
check "the session folder is under C:/clicktest/explore" bash -c '[[ "$1" =~ ^C:/clicktest/explore/explore-[a-z0-9]{8}$ ]]' _ "$explore_dir"
check "the working tree is sent there" contains "$calls" "tar -xf - -C '$explore_dir'"
check "uncommitted changes are sent too" bash -c 'tar -tf "$1" | grep -q uncommitted.txt' _ "$tmp/sent.tar"
check "the engine runs from the sent tree" \
  contains "$calls" "-File '$explore_dir/lib/clicktest/win/Clicktest.ps1' explore -ExploreDir '$explore_dir' -Action start -SourceDir '$explore_dir'"
check "without --, no arguments are sent: the engine uses CLICKTEST_APP_ARGS" bash -c '[[ "$1" != *-AppArguments* ]]' _ "$calls"
check "the state records the pid" grep -q "^PID=4242$" "$state"
check "and the Target" grep -q "^TARGET=ssh://agent@host$" "$state"
check "and the copies the engine made" grep -q "^COPY=C:/clicktest/explore/x/explore-copies/fixtures/app.db$" "$state"
rm "$repo/uncommitted.txt"

run_clicktest explore act --id SearchBox --action type --text ''
check "type with an empty --text is fine: it clears the field" [ "$status" -eq 0 ]
check "the empty text travels as b64:" contains "$calls" "-AutomationId 'SearchBox' -ElementAction type -Text 'b64:'"
check "it prints the engine's answer" [ "$out" == "OK" ]

run_clicktest explore act --id SearchBox --action type --text "it's"
check "text is sent as base64, so quotes cannot break the command" contains "$calls" "-Text 'b64:aXQncw=='"

run_clicktest explore act --id SearchBox --action type
check "type without --text is a wrong call" [ "$status" -eq 5 ]
check "it says how to clear a field" contains "$out" "pass --text '' to clear the field"

run_clicktest explore act --id SearchBox --action drag
check "an unknown element action is a wrong call" [ "$status" -eq 5 ]

FAKE_ENGINE_EXIT=1 run_clicktest explore act --id Missing --action click
check "a failed action is 1" [ "$status" -eq 1 ]

run_clicktest explore screenshot
check "screenshot asks the engine" contains "$calls" "explore -ExploreDir '$explore_dir' -Action screenshot"
check "and copies the PNG to the checkout" contains "$calls" "agent@host:$explore_dir/screenshot.png $repo/explore-screenshot.png"
check "it says where" contains "$out" "Screenshot: $repo/explore-screenshot.png"

run_clicktest explore tree --out "$tmp/tree.txt"
check "tree copies the dump to --out" contains "$calls" "agent@host:$explore_dir/tree.txt $tmp/tree.txt"
check "it says where" contains "$out" "Tree dump: $tmp/tree.txt"

run_clicktest explore stop
check "stop returns 0" [ "$status" -eq 0 ]
check "the engine stops the app" contains "$calls" "explore -ExploreDir '$explore_dir' -Action stop"
check "the session folder is removed" contains "$calls" "Remove-Item -Recurse -Force '$explore_dir'"
check "the state is removed" [ ! -f "$state" ]
check "it says what it stopped" contains "$out" "Stopped: process 4242 on 'ssh://agent@host'."

FAKE_ENGINE_EXIT=2 run_clicktest explore start --target ssh://agent@host
check "a failed build is 2" [ "$status" -eq 2 ]
check "nothing is recorded" [ ! -f "$state" ]
check "and the sent tree is removed" contains "$(tail -1 <<< "$calls")" "Remove-Item -Recurse -Force 'C:/clicktest/explore/explore-"

# --- The app's arguments after --
run_clicktest explore start --target ssh://agent@host -- --title 'two words' '' -x "it's \"q\"" --target
check "arguments after -- start the app" [ "$status" -eq 0 ]
check "they reach the engine intact: spaces, an empty one, a leading dash, quotes, a clicktest option" \
  [ "$(decode_app_args "$(app_args_sent)")" == "<--title><two words><><-x><it's \"q\"><--target>" ]
check "as one base64 value" contains "$calls" "-AppArguments 'b64:"
run_clicktest explore stop

run_clicktest explore start --target ssh://agent@host --
check "-- alone starts the app with no arguments: an empty list, not CLICKTEST_APP_ARGS" contains "$calls" "-AppArguments 'b64:'"
run_clicktest explore stop

CLICKTEST_APP_ARGS='--data copy:a.db --title "x y"' run_clicktest explore start --target ssh://agent@host
check "CLICKTEST_APP_ARGS from the environment travels to the Target, where it wins over the file" \
  contains "$calls" "\$env:CLICKTEST_APP_ARGS='--data copy:a.db --title \"x y\"'; powershell"
run_clicktest explore stop

printf 'CLICKTEST_APP_ARGS=--from file=1\n' > "$tmp/args.config"
CLICKTEST_CONFIG="$tmp/args.config" run_clicktest explore start --target ssh://agent@host
check "CLICKTEST_APP_ARGS from a CLICKTEST_CONFIG file travels, spaces and = kept" contains "$calls" "\$env:CLICKTEST_APP_ARGS='--from file=1'; "
CLICKTEST_CONFIG="$tmp/args.config" CLICKTEST_APP_ARGS=--env run_clicktest explore start --target ssh://agent@host
check "the environment wins over that file" contains "$calls" "\$env:CLICKTEST_APP_ARGS='--env'; "
run_clicktest explore stop

# --- clicktest.config named by CLICKTEST_CONFIG
printf 'CLICKTEST_FILTER=Category=Smoke\r\n' > "$tmp/other.config"
CLICKTEST_CONFIG="$tmp/other.config" run_clicktest check --target ssh://agent@host
check "a CLICKTEST_CONFIG file's values travel to the Target" contains "$calls" "\$env:CLICKTEST_FILTER='Category=Smoke'; powershell"
CLICKTEST_CONFIG="$tmp/other.config" CLICKTEST_FILTER=FromEnv run_clicktest check --target ssh://agent@host
check "the environment wins over that file" contains "$calls" "\$env:CLICKTEST_FILTER='FromEnv';"

# --- local explore
run_clicktest explore start --target local -- ''
check "local explore start runs this checkout's engine on the checkout" \
  contains "$calls" "Clicktest.ps1 explore -ExploreDir $repo/.clicktest-explore/explore-"
check "with the values unquoted" contains "$calls" "-Action start -SourceDir $repo -Target local -AppArguments b64:AA=="
check "an engine that reports no process is 3" [ "$status" -eq 3 ]
check "and leaves no session folder" bash -c '[ -z "$(ls -A "$1/.clicktest-explore" 2>/dev/null)" ]' _ "$repo"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
