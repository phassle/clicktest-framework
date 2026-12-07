#!/usr/bin/env bash
# Black-box tests for CLICKTEST_ENGINE=ps in ./clicktest: where the
# PowerShell engine runs and what is sent to it. ./clicktest runs from a
# copy in a temporary git repo with a local origin. powershell, pwsh, ssh and
# scp are fakes that log their arguments. Run with:
#   bash tests/clicktest/engine_ps_test.sh
# SC2016: the bash -c checks expand $1 in the inner shell. SC2209: ps is a value.
# shellcheck disable=SC2016,SC2209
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
mkdir -p "$tmp/repo/.agents/skills/click-test"
cp -R "$source_root/.agents/skills/click-test/scripts" "$tmp/repo/.agents/skills/click-test/"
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
cat > "$tmp/bin/powershell" <<'EOF'
#!/usr/bin/env bash
echo "powershell $*" >> "$FAKE_LOG"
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
    echo "Evidence: evidence/from-engine"; exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *"Clicktest.ps1' explore"*"-Action start"*)
    echo "Started: process 4242 on 'ssh://agent@host', working directory somewhere."; exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *"Clicktest.ps1' explore"*"-Action act"*) echo "OK"; exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *"Clicktest.ps1' explore"*) exit "${FAKE_ENGINE_EXIT:-0}" ;;
  *Clicktest.ps1*) echo "Evidence: evidence/from-engine"; exit "${FAKE_ENGINE_EXIT:-0}" ;;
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
EOF
chmod +x "$tmp/bin/"* "$tmp/pwsh-only/pwsh"

export FAKE_LOG="$tmp/calls.log"
original_path="$PATH"
export PATH="$tmp/bin:$PATH"
unset CLICKTEST_TARGET CLICKTEST_ENGINE CLICKTEST_SOLUTION CLICKTEST_PROJECT CLICKTEST_FILTER CLICKTEST_CONFIG

run_clicktest() {
  : > "$FAKE_LOG"
  out="$("$repo/clicktest" "$@" 2>&1)"
  status=$?
  calls="$(cat "$FAKE_LOG")"
}

# --- local
CLICKTEST_ENGINE=ps FAKE_PS_EXIT=4 run_clicktest run --target local --timeout 30 --wait 2
check "local run returns the engine's exit code" [ "$status" -eq 4 ]
check "local run calls Clicktest.ps1 run with the checkout and the options" \
  contains "$calls" "powershell -NoProfile -ExecutionPolicy Bypass -File $repo/lib/clicktest/win/Clicktest.ps1 run -SourceDir $repo -Target local -Timeout 30 -Wait 2"

CLICKTEST_ENGINE=ps run_clicktest check --target local
check "local check calls Clicktest.ps1 check" \
  contains "$calls" "-File $repo/lib/clicktest/win/Clicktest.ps1 check -SourceDir $repo -Target local"
check "local check passes no run options" bash -c '[[ "$1" != *-Timeout* ]]' _ "$calls"

CLICKTEST_ENGINE=ps PATH="$tmp/pwsh-only:$original_path" run_clicktest check --target local
check "local uses pwsh when powershell is absent" contains "$calls" "pwsh -NoProfile -ExecutionPolicy Bypass -File"
check "and does not call powershell" bash -c '[[ "$1" != powershell* ]]' _ "$calls"

# --- The default stays the bash engine
run_clicktest check --target local
check "without CLICKTEST_ENGINE, check runs the bash engine" contains "$calls" "powershell -NoProfile -NonInteractive -Command"
check "and never calls Clicktest.ps1" bash -c '[[ "$1" != *Clicktest.ps1* ]]' _ "$calls"

CLICKTEST_ENGINE=ps run_clicktest restore --target local
check "restore refuses a local Target" [ "$status" -eq 5 ]
check "with its own message" contains "$out" "local session"
check "and calls nothing" [ -z "$calls" ]

CLICKTEST_ENGINE=ps run_clicktest run --target nonsense
check "a malformed Target is refused before anything runs" [ "$status" -eq 5 ]
check "no fake was called for it" [ -z "$calls" ]

# --- ssh:// run
CLICKTEST_ENGINE=ps FAKE_ENGINE_EXIT=1 CLICKTEST_FILTER="it's" run_clicktest run --target ssh://agent@host --timeout 30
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
check "the engine's Evidence line stays the last line" [ "$(tail -1 <<< "$out")" == "Evidence: evidence/from-engine" ]
check "a run that ends normally needs no stop" bash -c '[[ "$1" != *"Clicktest.ps1'"'"' stop"* ]]' _ "$calls"

CLICKTEST_ENGINE=ps FAKE_INTERRUPT=1 run_clicktest run --target ssh://agent@host
run_id="$(sed -n "s#.*-RunId '\\([^']*\\)'.*#\\1#p" <<< "$calls" | head -1)"
check "Ctrl-C during a run exits 130" [ "$status" -eq 130 ]
check "it stops the run on the Target" \
  contains "$calls" "-File 'C:/clicktest/runs/$run_id/src/lib/clicktest/win/Clicktest.ps1' stop -RunId '$run_id'"
check "and removes its run folder" contains "$(tail -1 <<< "$calls")" "Remove-Item -Recurse -Force 'C:/clicktest/runs/$run_id'"
check "it says what it does" contains "$out" "Interrupted: stopping run $run_id on the Target."

CLICKTEST_ENGINE=ps FAKE_SSH_EXIT=255 run_clicktest run --target ssh://agent@host
check "an unreachable Target is exit 3" [ "$status" -eq 3 ]
check "it says so" contains "$out" "Could not reach the Target"
evidence_line="$(tail -1 <<< "$out")"
check "and still ends with the Evidence line" bash -c '[[ "$1" =~ ^Evidence:\ evidence/[0-9]{8}T ]]' _ "$evidence_line"
check "with not-ready.txt in it" [ -f "$repo/${evidence_line#Evidence: }/not-ready.txt" ]

CLICKTEST_ENGINE=ps run_clicktest run --target ssh://agent@host --wait abc
check "a malformed --wait is refused before the Target is touched" [ "$status" -eq 5 ]
check "no ssh for it" [ -z "$calls" ]

touch "$repo/untracked.txt"
CLICKTEST_ENGINE=ps run_clicktest run --target ssh://agent@host
check "a dirty tree is exit 5" [ "$status" -eq 5 ]
check "no ssh for a dirty tree" [ -z "$calls" ]
rm "$repo/untracked.txt"

(cd "$repo" && git commit -q --allow-empty -m unpushed)
CLICKTEST_ENGINE=ps run_clicktest run --target ssh://agent@host
check "an unpushed commit is exit 5" [ "$status" -eq 5 ]
check "it says to push" contains "$out" "push it first"

# --- ssh:// check
CLICKTEST_ENGINE=ps FAKE_ENGINE_EXIT=3 run_clicktest check --target ssh://agent@host
check "ssh:// check returns the engine's exit code" [ "$status" -eq 3 ]
check "check sends the engine into a folder of its own" contains "$calls" "tar -xf - -C 'C:/clicktest/runs/engine-"
check "and runs Clicktest.ps1 check" contains "$calls" "/lib/clicktest/win/Clicktest.ps1' check -Target 'ssh://agent@host'"
check "check needs no pushed commit" [ "$status" -ne 5 ]

CLICKTEST_ENGINE=ps FAKE_SSH_EXIT=255 run_clicktest check --target ssh://agent@host
check "an unreachable Target fails check with 3" [ "$status" -eq 3 ]
check "and says so" contains "$out" "Could not reach the Target"

# --- ssh:// restore
CLICKTEST_ENGINE=ps FAKE_ENGINE_EXIT=0 run_clicktest restore --target ssh://agent@host
check "a ready Target restores with 0" [ "$status" -eq 0 ]
check "restore asks the engine" contains "$calls" "/lib/clicktest/win/Clicktest.ps1' restore -Target 'ssh://agent@host'"
check "without --force it passes none" bash -c '[[ "$1" != *"-Target '"'"'ssh://agent@host'"'"' -Force"* ]]' _ "$calls"
check "a ready Target is not rebooted" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"

CLICKTEST_ENGINE=ps FAKE_ENGINE_EXIT=6 run_clicktest restore --target ssh://agent@host --force
check "a busy Target refuses with 6" [ "$status" -eq 6 ]
check "--force travels" contains "$calls" "restore -Target 'ssh://agent@host' -Force"
check "a busy Target is not rebooted" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"

CLICKTEST_ENGINE=ps run_clicktest restore --target ssh://agent@host --wait abc
check "a malformed --wait is refused" [ "$status" -eq 5 ]
check "before the Target is touched" [ -z "$calls" ]

CLICKTEST_ENGINE=ps FAKE_SSH_EXIT=255 run_clicktest restore --target ssh://agent@host
check "an unreachable Target fails restore with 3" [ "$status" -eq 3 ]
check "without a reboot" bash -c '[[ "$1" != *shutdown* ]]' _ "$calls"

# --- The reboot and the wait after it, with the clock, the sleep and the
# probes faked: SSH answers until DOWN_AT, the check passes from READY_AT.
reboot_and_wait() {
  local limit="$1"
  DOWN_AT="$2" READY_AT="$3" bash -c '
    CLICKTEST_LIB_DIR="$1/lib/clicktest"
    source "$CLICKTEST_LIB_DIR/engine.sh"
    clock=0
    _engine_ps_now() { echo "$clock"; }
    _engine_ps_sleep() { clock=$((clock + $1)); }
    _engine_ps_ssh_answers() { ((clock < DOWN_AT)); }
    _engine_ps_check_once() {
      if ((clock >= READY_AT)); then echo "Target is ready."; return 0; fi
      echo "  - The Desktop session is not logged on yet."; return 3
    }
    ssh_exec() { echo "ssh_exec $2" >> "$FAKE_LOG"; }
    _engine_ps_reboot_and_wait ssh://agent@host /repo "$2"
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

# --- explore
state="$repo/.clicktest-explore/state"

run_clicktest explore stop
check "without CLICKTEST_ENGINE there is no explore" [ "$status" -eq 5 ]
check "it is refused as before" contains "$out" "Unknown option: stop"

CLICKTEST_ENGINE=ps run_clicktest explore
check "explore with no action is a wrong call" [ "$status" -eq 5 ]
check "it lists the actions" contains "$out" "clicktest explore act --id"

CLICKTEST_ENGINE=ps run_clicktest explore stop --target ssh://agent@host
check "stop takes no --target: it acts on what start recorded" [ "$status" -eq 5 ]
check "it says so" contains "$out" "Unknown argument for 'explore stop': --target"

CLICKTEST_ENGINE=ps run_clicktest explore stop
check "stop with nothing started is a wrong call" [ "$status" -eq 5 ]
check "it says to start first" contains "$out" "No app is running"

CLICKTEST_ENGINE=ps run_clicktest explore start --target ssh://agent@host
check "start needs --database" [ "$status" -eq 5 ]
check "before the Target is touched" [ -z "$calls" ]

CLICKTEST_ENGINE=ps run_clicktest explore start --target ssh://agent@host --database fixtures/app.db --today 15/01/2026
check "a malformed --today is refused" [ "$status" -eq 5 ]

echo "not committed" > "$repo/uncommitted.txt"
FAKE_ARCHIVE="$tmp/sent.tar" CLICKTEST_ENGINE=ps run_clicktest explore start --target ssh://agent@host --database fixtures/app.db --today 2026-01-15
explore_dir="$(sed -n 's/^REMOTE_DIR=//p' "$state" 2>/dev/null)"
check "start returns 0" [ "$status" -eq 0 ]
check "it prints the engine's Started line" contains "$out" "Started: process 4242"
check "the session folder is under C:/clicktest/explore" bash -c '[[ "$1" =~ ^C:/clicktest/explore/explore-[a-z0-9]{8}$ ]]' _ "$explore_dir"
check "the working tree is sent there" contains "$calls" "tar -xf - -C '$explore_dir'"
check "uncommitted changes are sent too" bash -c 'tar -tf "$1" | grep -q uncommitted.txt' _ "$tmp/sent.tar"
check "the engine runs from the sent tree" \
  contains "$calls" "-File '$explore_dir/lib/clicktest/win/Clicktest.ps1' explore -ExploreDir '$explore_dir' -Action start -SourceDir '$explore_dir'"
check "the database and --today travel" contains "$calls" "-Database 'fixtures/app.db' -Today 2026-01-15"
check "the state records the pid" grep -q "^PID=4242$" "$state"
check "and the Target" grep -q "^TARGET=ssh://agent@host$" "$state"
rm "$repo/uncommitted.txt"

CLICKTEST_ENGINE=ps run_clicktest explore act --id SearchBox --action type --text ''
check "type with an empty --text is fine: it clears the field" [ "$status" -eq 0 ]
check "the empty text travels as b64:" contains "$calls" "-AutomationId 'SearchBox' -ElementAction type -Text 'b64:'"
check "it prints the engine's answer" [ "$out" == "OK" ]

CLICKTEST_ENGINE=ps run_clicktest explore act --id SearchBox --action type --text "it's"
check "text is sent as base64, so quotes cannot break the command" contains "$calls" "-Text 'b64:aXQncw=='"

CLICKTEST_ENGINE=ps run_clicktest explore act --id SearchBox --action type
check "type without --text is a wrong call" [ "$status" -eq 5 ]
check "it says how to clear a field" contains "$out" "pass --text '' to clear the field"

CLICKTEST_ENGINE=ps run_clicktest explore act --id SearchBox --action drag
check "an unknown element action is a wrong call" [ "$status" -eq 5 ]

CLICKTEST_ENGINE=ps FAKE_ENGINE_EXIT=1 run_clicktest explore act --id Missing --action click
check "a failed action is 1" [ "$status" -eq 1 ]

CLICKTEST_ENGINE=ps run_clicktest explore screenshot
check "screenshot asks the engine" contains "$calls" "explore -ExploreDir '$explore_dir' -Action screenshot"
check "and copies the PNG to the checkout" contains "$calls" "agent@host:$explore_dir/screenshot.png $repo/explore-screenshot.png"
check "it says where" contains "$out" "Screenshot: $repo/explore-screenshot.png"

CLICKTEST_ENGINE=ps run_clicktest explore tree --out "$tmp/tree.txt"
check "tree copies the dump to --out" contains "$calls" "agent@host:$explore_dir/tree.txt $tmp/tree.txt"
check "it says where" contains "$out" "Tree dump: $tmp/tree.txt"

CLICKTEST_ENGINE=ps run_clicktest explore stop
check "stop returns 0" [ "$status" -eq 0 ]
check "the engine stops the app" contains "$calls" "explore -ExploreDir '$explore_dir' -Action stop"
check "the session folder is removed" contains "$calls" "Remove-Item -Recurse -Force '$explore_dir'"
check "the state is removed" [ ! -f "$state" ]
check "it says what it stopped" contains "$out" "Stopped: process 4242 on 'ssh://agent@host'."

CLICKTEST_ENGINE=ps FAKE_ENGINE_EXIT=2 run_clicktest explore start --target ssh://agent@host --database fixtures/app.db
check "a failed build is 2" [ "$status" -eq 2 ]
check "nothing is recorded" [ ! -f "$state" ]
check "and the sent tree is removed" contains "$(tail -1 <<< "$calls")" "Remove-Item -Recurse -Force 'C:/clicktest/explore/explore-"

: > "$FAKE_LOG"
out="$(CLICKTEST_ENGINE=ps "$repo/.agents/skills/click-test/scripts/explore-act.sh" --id SearchBox --action type 2>&1)"
check "the skill's script goes to clicktest explore with CLICKTEST_ENGINE=ps" contains "$out" "pass --text '' to clear the field"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
