#!/usr/bin/env bash
# The caller's side of the Run command. The engine (lib/clicktest/win) does
# the work on the machine that runs the Click tests; this file decides where
# that is, carries the engine and the code there, and the Evidence back.
#   local    runs the engine from this checkout
#   ssh://   sends the engine to the Target and runs it there over SSH. Over
#            SSH the Target's default shell is Windows PowerShell
#            (infra/azure/bootstrap.ps1 sets it).

# The checkout this file is in: what is built, tested and explored.
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly CLICKTEST_RUNS_DIR='C:/clicktest/runs'
readonly CLICKTEST_EXPLORE_DIR='C:/clicktest/explore'
# How long restore waits for a rebooted Target, in minutes, without --wait.
readonly CLICKTEST_RESTORE_WAIT_MINUTES=10

# --- Arguments ---------------------------------------------------------------

# validate_address ADDRESS: exactly "local" or "ssh://user@host[:port]".
validate_address() {
  [[ "$1" == "local" || "$1" =~ ^ssh://[A-Za-z0-9._-]+@[A-Za-z0-9.-]+(:[0-9]+)?$ ]]
}

# resolve_target TARGET_FLAG
# Prints the Target: --target, else $CLICKTEST_TARGET. Exits 5 when neither
# is set or the address is malformed.
resolve_target() {
  local target="${1:-${CLICKTEST_TARGET:-}}"
  if [[ -z "$target" ]]; then
    echo "No Target given. Pass --target or set the CLICKTEST_TARGET environment variable." \
      "The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi
  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi
  echo "$target"
}

# require_whole_number FLAG VALUE UNIT: exits 5 unless VALUE is empty or a
# positive whole number.
require_whole_number() {
  if [[ -n "$2" && ! "$2" =~ ^[1-9][0-9]*$ ]]; then
    echo "Malformed $1: '$2'. It must be a positive whole number of $3." >&2
    exit 5
  fi
}

random_suffix() { LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom 2>/dev/null | head -c 4; }

# caller_identity: user@host, stored in the lock so a waiting run can name it.
caller_identity() { echo "$(id -un 2>/dev/null || whoami)@$(hostname -s 2>/dev/null || hostname)"; }

# --- Reaching the Target -------------------------------------------------------
# The only functions that call ssh, scp or PowerShell, so tests can fake them.

parse_ssh_target() {
  local address="${1#ssh://}"
  local hostport="${address#*@}"
  SSH_USER="${address%%@*}"
  SSH_HOST="${hostport%%:*}"
  SSH_PORT="22"
  [[ "$hostport" == *:* ]] && SSH_PORT="${hostport##*:}"
}

# ssh_exec TARGET COMMAND: runs a PowerShell command line on an ssh:// Target.
ssh_exec() {
  parse_ssh_target "$1"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" "$2"
}

# ssh_send_archive TARGET DIR: extracts the tar archive on stdin into DIR.
# The code travels this way, so the Target needs no GitHub credentials.
ssh_send_archive() {
  parse_ssh_target "$1"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" "tar -xf - -C '$2'"
}

# scp_fetch TARGET REMOTE_PATH LOCAL_PATH
scp_fetch() {
  parse_ssh_target "$1"
  scp -o BatchMode=yes -o ConnectTimeout=10 -P "$SSH_PORT" -r "$SSH_USER@$SSH_HOST:$2" "$3"
}

# engine_local ARGS...: runs this checkout's engine here, with Windows
# PowerShell, or pwsh where it is missing.
engine_local() {
  local shell=powershell
  command -v powershell >/dev/null 2>&1 || shell=pwsh
  "$shell" -NoProfile -ExecutionPolicy Bypass -File "$REPO_DIR/lib/clicktest/win/Clicktest.ps1" "$@"
}

# engine_remote TARGET DIR ARGS...: runs the engine sent into DIR. ARGS are
# a PowerShell command line: values in single quotes.
engine_remote() {
  local target="$1" dir="$2"
  shift 2
  ssh_exec "$target" "$(forwarded_config)powershell -NoProfile -ExecutionPolicy Bypass -File '$dir/lib/clicktest/win/Clicktest.ps1' $*; exit \$LASTEXITCODE"
}

# engine_sent TARGET REPO_DIR ARGS...
# Sends the engine from the working tree to a folder of its own, runs it
# there and removes the folder. Needs no commit. Returns the engine's exit
# code, or ssh's (255).
engine_sent() {
  local target="$1" repo_dir="$2"
  shift 2
  local dir status=255
  dir="$CLICKTEST_RUNS_DIR/engine-$(date -u +%Y%m%dT%H%M%SZ)-$(random_suffix)"
  if ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$dir' | Out-Null" >/dev/null &&
    (COPYFILE_DISABLE=1 tar -cf - -C "$repo_dir" lib/clicktest/win | ssh_send_archive "$target" "$dir"); then
    status=0
    engine_remote "$target" "$dir" "$@" || status=$?
  fi
  ssh_exec "$target" "Remove-Item -Recurse -Force '$dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  return "$status"
}

# forwarded_config: PowerShell assignments for what this side overrides:
# a CLICKTEST_* environment variable, or a line of the file CLICKTEST_CONFIG
# names. The Target reads the clicktest.config that travelled with the code.
forwarded_config() {
  local key value line quote="'"
  for key in CLICKTEST_SOLUTION CLICKTEST_PROJECT CLICKTEST_FILTER CLICKTEST_APP_EXE CLICKTEST_APP_ARGS; do
    value="${!key:-}"
    if [[ -z "$value" && -f "${CLICKTEST_CONFIG:-}" ]]; then
      line="$(grep -m1 "^$key=" "$CLICKTEST_CONFIG" | tr -d '\r')"
      value="${line#*=}"
    fi
    [[ -n "$value" ]] && printf "\$env:%s='%s'; " "$key" "${value//$quote/$quote$quote}"
  done
}

# --- check -------------------------------------------------------------------

# clicktest_check TARGET_FLAG
clicktest_check() {
  local target status=0
  target="$(resolve_target "$1")" || exit $?
  if [[ "$target" == "local" ]]; then
    engine_local check -Target local
    exit $?
  fi
  engine_sent "$target" "$REPO_DIR" check -Target "'$target'" || status=$?
  if [[ "$status" -ne 0 && "$status" -ne 3 ]]; then
    echo "Could not reach the Target at '$target'." >&2
    exit 3
  fi
  exit "$status"
}

# --- run ---------------------------------------------------------------------

# clear_previous_evidence EVIDENCE_DIR
# Removes the earlier runs' folders, so only the coming run's Evidence is
# there and nobody reads an older run's screenshots by mistake. It removes
# only folders named like a run id (<UTC time>-<commit or nogit>-<4 chars>),
# never any other file or folder. Here, not in the engine: in both modes the
# caller's evidence/ is on this side.
clear_previous_evidence() {
  local entry
  for entry in "$1"/*; do
    [[ -d "$entry" && ! -L "$entry" ]] || continue
    [[ "$(basename "$entry")" =~ ^[0-9]{8}T[0-9]{6}Z-([0-9a-f]{4,40}|nogit)-[a-z0-9]{4}$ ]] || continue
    rm -rf "$entry"
  done
}

# clicktest_run TARGET_FLAG TIMEOUT_FLAG WAIT_FLAG SPEC_FLAG
# local tests this checkout as it is. ssh:// tests the pushed commit, so the
# Evidence always belongs to a known commit. The run id is made here in both
# modes, so this side knows the Evidence folder for the evidence page.
clicktest_run() {
  local target timeout_flag="$2" wait_flag="$3" spec="$4"
  target="$(resolve_target "$1")" || exit $?
  require_whole_number --timeout "$timeout_flag" seconds
  require_whole_number --wait "$wait_flag" minutes
  if [[ -n "$spec" && ! "$spec" =~ ^[1-9][0-9]*$ ]]; then
    echo "Malformed --spec: '$spec'. It must be the Spec's issue number." >&2
    exit 5
  fi
  if [[ "$target" == "local" ]]; then
    clear_previous_evidence "$REPO_DIR/evidence"
    local run_id status=0
    run_id="$(new_run_id "$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || echo nogit)")"
    engine_local run -SourceDir "$REPO_DIR" -Target local \
      ${timeout_flag:+-Timeout "$timeout_flag"} ${wait_flag:+-Wait "$wait_flag"} -RunId "$run_id" || status=$?
    finish_run "$run_id" "$status" "$spec" "$target"
  fi

  if [[ -n "$(git -C "$REPO_DIR" status --porcelain 2>/dev/null)" ]]; then
    echo "The working tree is dirty. 'clicktest run' in ssh:// mode stops before it touches the Target, so that Evidence always belongs to a known commit: commit or stash your changes first." >&2
    exit 5
  fi
  local commit
  commit="$(git -C "$REPO_DIR" rev-parse HEAD)"
  if ! git -C "$REPO_DIR" branch -r --contains "$commit" 2>/dev/null | grep -q 'origin/'; then
    echo "Commit $commit is not pushed to origin. 'clicktest run' in ssh:// mode tests the pushed commit: push it first." >&2
    exit 5
  fi

  clear_previous_evidence "$REPO_DIR/evidence"
  local run_id
  run_id="$(new_run_id "$(git -C "$REPO_DIR" rev-parse --short "$commit")")"
  local run_dir="$CLICKTEST_RUNS_DIR/$run_id"
  local src="$run_dir/src"

  # Until the run ends normally, any exit (Ctrl-C, a killed client) stops it
  # on the Target, so it does not hold the lock until it goes stale. The
  # trap reads globals: whether it still sees locals differs by bash version.
  _RUN_TARGET="$target" _RUN_ID="$run_id" _RUN_DIR="$run_dir"
  trap 'stop_interrupted_run' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  local status=255
  if ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$src' | Out-Null" >/dev/null &&
    (git -C "$REPO_DIR" archive --format=tar "$commit" | ssh_send_archive "$target" "$src"); then
    status=0
    engine_remote "$target" "$src" run -SourceDir "'$src'" -Target "'$target'" -RunId "'$run_id'" -Caller "'$(caller_identity)'" \
      ${timeout_flag:+-Timeout "$timeout_flag"} ${wait_flag:+-Wait "$wait_flag"} || status=$?
    mkdir -p "$REPO_DIR/evidence"
    scp_fetch "$target" "$src/evidence/$run_id" "$REPO_DIR/evidence/" >/dev/null 2>&1 || true
  fi
  ssh_exec "$target" "Remove-Item -Recurse -Force '$run_dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  trap - EXIT INT TERM

  # 0 to 6 come from the engine; anything else is ssh failing.
  if [[ "$status" -gt 6 ]]; then
    local evidence_dir="$REPO_DIR/evidence/$run_id"
    mkdir -p "$evidence_dir"
    echo "Could not reach the Target at '$target'." | tee "$evidence_dir/not-ready.txt" >&2
    echo "exit-code: 3" > "$evidence_dir/exit-code"
    status=3
  fi
  finish_run "$run_id" "$status" "$spec" "$target"
}

# new_run_id COMMIT_SHORT: <UTC time>-<commit or nogit>-<4 chars>.
new_run_id() { echo "$(date -u +%Y%m%dT%H%M%SZ)-$1-$(random_suffix)"; }

# finish_run RUN_ID STATUS SPEC TARGET
# The run's last lines: the evidence page, then the Evidence line. Exits
# with the engine's STATUS. 5 is a wrong call, which leaves no Evidence.
finish_run() {
  local run_id="$1" status="$2"
  if [[ "$status" -ne 5 ]]; then
    write_evidence_page "$run_id" "$3" "$4"
    echo "Evidence: evidence/$run_id"
  fi
  exit "$status"
}

# write_evidence_page RUN_ID SPEC TARGET
# PrComment writes evidence.html into the run's Evidence, from the Spec's
# Scenarios and the run's screenshots, as the Outer loop workflow does. It
# runs here, on the caller, in both modes: this is where the Evidence ends
# up, and where gh is logged in. It never changes the run's exit code: when
# it cannot write the page, it says why in one line. The Outer loop passes
# no --spec: its workflow writes the page from the pull request.
write_evidence_page() {
  local run_id="$1" spec="$2" target="$3"
  local dir="evidence/$run_id"
  if [[ -z "$spec" ]]; then
    echo "No evidence page: no Spec given. Pass --spec <n> to write evidence.html."
    return 0
  fi
  if [[ ! -f "$REPO_DIR/$dir/test-results.trx" ]]; then
    echo "No evidence page: the run left no test report."
    return 0
  fi
  local repo output status=0 project
  if ! repo="$(cd "$REPO_DIR" && gh repo view --json nameWithOwner --jq .nameWithOwner 2>&1)"; then
    echo "No evidence page: gh could not name this repo ($(last_line "$repo"))."
    return 0
  fi
  project="$(config_value CLICKTEST_PROJECT)"
  output="$(cd "$REPO_DIR" && dotnet run --project src/PrComment/PrComment.csproj --configuration Release -- \
    --repo "$repo" --spec "$spec" --page-only --click-tests-dir "$(dirname "$project")" \
    --trx "$dir/test-results.trx" --evidence-dir "$dir" --run-label "Inner loop: $run_id on $target" 2>&1)" || status=$?
  if [[ -f "$REPO_DIR/$dir/evidence.html" ]]; then
    echo "Evidence page: $dir/evidence.html"
  else
    echo "No evidence page: PrComment exited $status ($(last_line "$output"))."
  fi
  return 0
}

# last_line TEXT: its last line that is not blank.
last_line() { grep -v '^[[:space:]]*$' <<< "$1" | tail -n1 | tr -d '\r'; }

# config_value KEY: a clicktest.config value as the engine reads it: the
# environment wins, else the file's last line for KEY (the file
# CLICKTEST_CONFIG names, or clicktest.config in this checkout).
config_value() {
  local value="${!1:-}" file="${CLICKTEST_CONFIG:-$REPO_DIR/clicktest.config}"
  if [[ -z "$value" && -f "$file" ]]; then
    value="$(sed -n "s/^$1=//p" "$file" | tr -d '\r' | tail -n1)"
  fi
  echo "$value"
}

# stop_interrupted_run: the EXIT trap of an ssh:// run. Ends the run's
# engine, steps and tasks and releases its lock (Clicktest.ps1 stop), then
# removes its run folder.
stop_interrupted_run() {
  trap '' INT TERM
  echo "Interrupted: stopping run $_RUN_ID on the Target." >&2
  local engine="$_RUN_DIR/src/lib/clicktest/win/Clicktest.ps1"
  ssh_exec "$_RUN_TARGET" "if (Test-Path '$engine') { powershell -NoProfile -ExecutionPolicy Bypass -File '$engine' stop -RunId '$_RUN_ID' }" >/dev/null 2>&1 || true
  ssh_exec "$_RUN_TARGET" "Remove-Item -Recurse -Force '$_RUN_DIR' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
}

# --- restore -----------------------------------------------------------------

# clicktest_restore TARGET_FLAG WAIT_FLAG FORCE_FLAG
# The engine says whether the Target is ready (0), not ready for a reason a
# reboot does not fix (3), busy (6) or needs a reboot (10). On 10 this
# reboots it and waits for it to come back ready.
clicktest_restore() {
  local target wait_flag="$2" force=""
  target="$(resolve_target "$1")" || exit $?
  if [[ "$target" == "local" ]]; then
    echo "clicktest restore is for an ssh:// Target: it reboots the machine, and a local one is the machine you are on." >&2
    exit 5
  fi
  require_whole_number --wait "$wait_flag" minutes
  [[ "$3" == "true" ]] && force="-Force"
  local status=0
  engine_sent "$target" "$REPO_DIR" restore -Target "'$target'" $force || status=$?
  case "$status" in
    0)
      echo "Nothing to restore."
      exit 0
      ;;
    3 | 6) exit "$status" ;;
    10) ;;
    *)
      echo "Could not reach the Target at '$target'." >&2
      exit 3
      ;;
  esac
  reboot_and_wait "$target" $((${wait_flag:-$CLICKTEST_RESTORE_WAIT_MINUTES} * 60))
  exit $?
}

# reboot_and_wait TARGET LIMIT_SECONDS
# Reboots TARGET, waits for SSH to stop answering (at most two minutes),
# then asks the engine's restore decision every 15 seconds until the Target
# is ready: auto-logon takes a while after boot. Returns 0 when ready, and 3
# at LIMIT_SECONDS or as soon as only reasons a reboot does not fix are left.
# The clock, the sleep and both probes are functions, so tests can fake them.
reboot_and_wait() {
  local target="$1" limit="$2"
  echo "Rebooting the Target at '$target'..."
  ssh_exec "$target" 'shutdown.exe /r /t 0 /f /c "clicktest restore: the Desktop session was not ready"' >/dev/null 2>&1 || true
  local start
  start="$(now)"
  while ssh_answers "$target" && (($(now) - start < 120)); do
    pause 5
  done
  echo "The Target is restarting. Waiting up to $((limit / 60)) minutes for it to be ready..."
  local report="" elapsed status
  while true; do
    elapsed=$(($(now) - start))
    status=0
    report="$(restore_once "$target" 2>&1)" || status=$?
    if ((status == 0)); then
      echo "Target is ready after ${elapsed}s:"
      echo "$report"
      return 0
    fi
    if ((status == 3)); then
      echo "The Target is back after ${elapsed}s, but still not ready:" >&2
      echo "$report" >&2
      return 3
    fi
    if ((elapsed >= limit)); then
      echo "Target is still not ready after ${elapsed}s:" >&2
      echo "${report:-It does not answer on SSH.}" >&2
      return 3
    fi
    echo "  ${elapsed}s: not ready yet ($(first_reason "$report"))"
    pause 15
  done
}

# first_reason REPORT: the first "  - reason" line of a check's report.
first_reason() {
  local line
  while IFS= read -r line; do
    if [[ "$line" == "  - "* ]]; then
      echo "${line#  - }"
      return
    fi
  done <<< "$1"
  echo "no answer on SSH"
}

now() { date -u +%s; }
pause() { sleep "$1"; }
ssh_answers() { ssh_exec "$1" "exit 0" >/dev/null 2>&1; }
# -Force: the reboot is done, so a lock taken since then does not matter.
restore_once() { engine_sent "$1" "$REPO_DIR" restore -Target "'$1'" -Force; }

# --- explore -----------------------------------------------------------------
# The app for an agent to learn before it writes a Click test. start records
# the session in .clicktest-explore/state; the other actions act on what it
# recorded. On an ssh:// Target start sends the working tree, uncommitted
# changes included, into C:/clicktest/explore/<id>, and the engine runs from
# there after. Explore takes no lock.

readonly EXPLORE_USAGE="Usage: clicktest explore start [--target <local|ssh://user@host[:port]>] [-- <app arguments...>]
       clicktest explore stop
       clicktest explore screenshot [--out <path>]
       clicktest explore tree [--out <path>]
       clicktest explore act --id <AutomationId> --action click|type|read [--text <value>]

start passes everything after -- to the app as it is; without --, the app
gets CLICKTEST_APP_ARGS from clicktest.config. An argument copy:<path>
becomes the path of a copy of that file, made for the session and removed
by stop, so the app can write to it. For example:
  clicktest explore start -- --name 'Two words' --data copy:data/app.db"

# clicktest_explore ACTION [OPTIONS...]
clicktest_explore() {
  local action="${1:-}"
  [[ $# -gt 0 ]] && shift
  local target_flag="" out="" id="" element_action="" text="" text_given=false
  local app_args=() app_args_given=false
  while [[ $# -gt 0 ]]; do
    local option="$1"
    case "$action:$option" in
      start:--)
        shift
        app_args=("$@") app_args_given=true
        break
        ;;
      start:--target | screenshot:--out | tree:--out | act:--id | act:--action | act:--text) ;;
      *)
        echo "Unknown argument for 'explore $action': $option" >&2
        if [[ "$action" == "start" ]]; then
          echo "The app's own arguments go after --, or in CLICKTEST_APP_ARGS in clicktest.config." >&2
        fi
        echo "$EXPLORE_USAGE" >&2
        exit 5
        ;;
    esac
    if [[ $# -lt 2 ]]; then
      echo "$option needs a value." >&2
      exit 5
    fi
    case "$option" in
      --target) target_flag="$2" ;;
      --out) out="$2" ;;
      --id) id="$2" ;;
      --action) element_action="$2" ;;
      --text) text="$2" text_given=true ;;
    esac
    shift 2
  done

  local state_file="$REPO_DIR/.clicktest-explore/state"
  case "$action" in
    start)
      if [[ "$app_args_given" == "true" ]]; then
        explore_start "$state_file" "$target_flag" "$(encode_app_args ${app_args[@]+"${app_args[@]}"})"
      fi
      explore_start "$state_file" "$target_flag" ""
      ;;
    stop | screenshot | tree | act) ;;
    *)
      echo "Unknown explore action: '$action'." >&2
      echo "$EXPLORE_USAGE" >&2
      exit 5
      ;;
  esac

  if [[ "$action" == "act" ]]; then
    if [[ -z "$id" ]]; then
      echo "An AutomationId is required: --id <AutomationId>." >&2
      exit 5
    fi
    if [[ "$element_action" != "click" && "$element_action" != "type" && "$element_action" != "read" ]]; then
      echo "Malformed action: '$element_action'. Use click, type or read." >&2
      exit 5
    fi
    if [[ "$element_action" == "type" && "$text_given" != "true" ]]; then
      echo "--text <value> is required for the 'type' action; pass --text '' to clear the field." >&2
      exit 5
    fi
  fi

  if ! read_explore_state "$state_file"; then
    echo "No app is running. Start one with 'clicktest explore start' first." >&2
    exit 5
  fi
  local target="$EXPLORE_TARGET" dir="$EXPLORE_DIR" status=0 output
  case "$action" in
    stop)
      explore_engine "$target" "$dir" -Action stop >/dev/null || true
      if [[ "$target" != "local" ]]; then
        ssh_exec "$target" "Remove-Item -Recurse -Force '$dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
      fi
      rm -f "$state_file"
      echo "Stopped: process $EXPLORE_PID on '$target'."
      exit 0
      ;;
    screenshot | tree)
      local name="screenshot.png" default="explore-screenshot.png"
      if [[ "$action" == "tree" ]]; then
        name="tree.txt" default="explore-tree.txt"
      fi
      out="${out:-$REPO_DIR/$default}"
      explore_engine "$target" "$dir" -Action "$action" >/dev/null || exit 1
      if [[ "$target" == "local" ]]; then
        cp "$dir/$name" "$out" || exit 1
      else
        scp_fetch "$target" "$dir/$name" "$out" >/dev/null || exit 1
      fi
      if [[ "$action" == "tree" ]]; then
        cat "$out"
        echo "Tree dump: $out"
      else
        echo "Screenshot: $out"
      fi
      exit 0
      ;;
    act)
      # Text travels as base64: Windows PowerShell 5.1 drops an empty argument.
      output="$(explore_engine "$target" "$dir" -Action act -AutomationId "'$id'" -ElementAction "$element_action" \
        -Text "'b64:$(printf '%s' "$text" | base64 | tr -d '\n')'")" || status=$?
      [[ -n "$output" ]] && echo "$output"
      [[ "$status" -eq 0 ]] || exit 1
      exit 0
      ;;
  esac
}

# encode_app_args ARGS...: b64:<base64 of each argument followed by a NUL>.
# Windows PowerShell 5.1 drops an empty argument, and quotes would need
# escaping twice on the way. No arguments is "b64:", an empty list.
encode_app_args() {
  if [[ $# -eq 0 ]]; then
    echo "b64:"
    return
  fi
  echo "b64:$(printf '%s\0' "$@" | base64 | tr -d '\n')"
}

# explore_start STATE_FILE TARGET_FLAG ENCODED_ARGS
# ENCODED_ARGS is encode_app_args's, or empty for CLICKTEST_APP_ARGS.
explore_start() {
  local state_file="$1" target encoded_args="$3"
  target="$(resolve_target "$2")" || exit $?

  local id dir source_dir
  id="explore-$(random_suffix)$(random_suffix)"
  if [[ "$target" == "local" ]]; then
    dir="$REPO_DIR/.clicktest-explore/$id"
    source_dir="$REPO_DIR"
    mkdir -p "$dir"
  else
    dir="$CLICKTEST_EXPLORE_DIR/$id"
    source_dir="$dir"
    if ! ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$dir' | Out-Null" >/dev/null ||
      ! tar_working_tree | ssh_send_archive "$target" "$dir"; then
      echo "Could not send the working tree to the Target at '$target'." >&2
      remove_explore_dir "$target" "$dir"
      exit 3
    fi
  fi

  local output status=0 app_args_option=()
  [[ -n "$encoded_args" ]] && app_args_option=(-AppArguments "'$encoded_args'")
  output="$(explore_engine "$target" "$dir" -Action start -SourceDir "'$source_dir'" -Target "'$target'" \
    ${app_args_option[@]+"${app_args_option[@]}"})" || status=$?
  [[ -n "$output" ]] && echo "$output"
  local pid
  pid="$(sed -n 's/^Started: process \([0-9][0-9]*\) .*/\1/p' <<< "$output")"
  if [[ "$status" -ne 0 || -z "$pid" ]]; then
    # Nothing is recorded, so nothing would ever remove the folder.
    remove_explore_dir "$target" "$dir"
    if [[ "$status" -eq 0 || "$status" -gt 6 ]]; then
      status=3
    fi
    exit "$status"
  fi
  mkdir -p "$(dirname "$state_file")"
  # The copies live in the session folder, which stop removes; recorded so
  # they can be found during the session.
  {
    printf 'EXPLORE_ID=%s\nTARGET=%s\nREMOTE_DIR=%s\nPID=%s\n' "$id" "$target" "$dir" "$pid"
    sed -n 's/^Copy: /COPY=/p' <<< "$output"
  } > "$state_file"
  exit 0
}

remove_explore_dir() {
  if [[ "$1" == "local" ]]; then
    rm -rf "$2"
  else
    ssh_exec "$1" "Remove-Item -Recurse -Force '$2' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  fi
}

# explore_engine TARGET EXPLORE_DIR ARGS...
# Runs Clicktest.ps1 explore: this checkout's engine locally, the one sent
# into EXPLORE_DIR on an ssh:// Target. Values in ARGS are in PowerShell
# single quotes, for the SSH command line.
explore_engine() {
  local target="$1" dir="$2"
  shift 2
  if [[ "$target" == "local" ]]; then
    # No command line to parse locally: take the quotes off again.
    local args=() arg
    for arg in "$@"; do
      arg="${arg#\'}"
      args+=("${arg%\'}")
    done
    engine_local explore -ExploreDir "$dir" "${args[@]}"
    return $?
  fi
  engine_remote "$target" "$dir" explore -ExploreDir "'$dir'" "$@"
}

# read_explore_state STATE_FILE
# Sets EXPLORE_TARGET, EXPLORE_DIR and EXPLORE_PID; fails when incomplete.
read_explore_state() {
  [[ -f "$1" ]] || return 1
  EXPLORE_TARGET="" EXPLORE_DIR="" EXPLORE_PID=""
  local line
  while IFS= read -r line; do
    case "$line" in
      TARGET=*) EXPLORE_TARGET="${line#TARGET=}" ;;
      REMOTE_DIR=*) EXPLORE_DIR="${line#REMOTE_DIR=}" ;;
      PID=*) EXPLORE_PID="${line#PID=}" ;;
    esac
  done < "$1"
  [[ -n "$EXPLORE_TARGET" && -n "$EXPLORE_DIR" && -n "$EXPLORE_PID" ]]
}

# tar_working_tree: the working tree as tar on stdout, uncommitted changes
# included: exploring happens before there is a commit to push.
# COPYFILE_DISABLE=1 stops macOS tar from adding ._<name> files, which
# dotnet build fails on (CS2015).
tar_working_tree() {
  (cd "$REPO_DIR" && COPYFILE_DISABLE=1 tar -cf - --exclude='.git' --exclude='evidence' --exclude='bin' --exclude='obj' \
    --exclude='.clicktest-explore' --exclude='.claude' .)
}
