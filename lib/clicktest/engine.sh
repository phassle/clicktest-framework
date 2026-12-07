#!/usr/bin/env bash
# The client side of the PowerShell engine (lib/clicktest/win), which
# CLICKTEST_ENGINE=ps selects for check, run, restore and explore. It decides
# where the engine runs and carries the code there and the Evidence back;
# the engine does the rest. Needs common.sh, run.sh and lock.sh sourced.

# How long restore waits for a rebooted Target, in minutes, without --wait.
readonly ENGINE_PS_RESTORE_WAIT_MINUTES=10

# engine_ps SUBCOMMAND TARGET_FLAG TIMEOUT_FLAG WAIT_FLAG [FORCE_FLAG]
# Runs check, run or restore on the PowerShell engine and exits with its
# exit code.
engine_ps() {
  local subcommand="$1" target_flag="$2" timeout_flag="$3" wait_flag="$4" force_flag="${5:-false}"
  local repo_dir
  repo_dir="$(cd "$CLICKTEST_LIB_DIR/../.." && pwd)"

  local target
  target="$(resolve_target "$target_flag")" || exit $?
  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi

  if [[ "$subcommand" == "restore" ]]; then
    _engine_ps_restore "$target" "$repo_dir" "$wait_flag" "$force_flag"
  fi

  if [[ "$target" == "local" ]]; then
    local options=()
    if [[ "$subcommand" == "run" ]]; then
      [[ -n "$timeout_flag" ]] && options+=(-Timeout "$timeout_flag")
      [[ -n "$wait_flag" ]] && options+=(-Wait "$wait_flag")
    fi
    "$(_engine_ps_shell)" -NoProfile -ExecutionPolicy Bypass -File "$CLICKTEST_LIB_DIR/win/Clicktest.ps1" "$subcommand" \
      -SourceDir "$repo_dir" -Target local ${options[@]+"${options[@]}"}
    exit $?
  fi

  if [[ "$subcommand" == "check" ]]; then
    local status=0
    _engine_ps_ssh_engine "$target" "$repo_dir" check -Target "'$target'" || status=$?
    if [[ "$status" -ne 0 && "$status" -ne 3 ]]; then
      echo "Could not reach the Target at '$target'." >&2
      exit 3
    fi
    exit "$status"
  fi
  _engine_ps_ssh_run "$target" "$repo_dir" "$timeout_flag" "$wait_flag"
}

# _engine_ps_shell: Windows PowerShell, or pwsh where it is missing.
_engine_ps_shell() {
  if command -v powershell >/dev/null 2>&1; then echo powershell; else echo pwsh; fi
}

# _engine_ps_ssh_engine TARGET REPO_DIR ENGINE_ARGS...
# Sends the engine from the working tree to a folder of its own, runs
# Clicktest.ps1 with ENGINE_ARGS there, and removes the folder. Needs no
# commit. Returns the engine's exit code, or ssh's (255) when it failed.
_engine_ps_ssh_engine() {
  local target="$1" repo_dir="$2"
  shift 2
  local dir
  dir="$RUN_REMOTE_BASE_DIR/engine-$(date -u +%Y%m%dT%H%M%SZ)-$(run_id_random_suffix)"
  local status=255
  if ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$dir' | Out-Null" >/dev/null &&
    (COPYFILE_DISABLE=1 tar -cf - -C "$repo_dir" lib/clicktest/win | ssh_send_archive "$target" "$dir"); then
    status=0
    ssh_exec "$target" "powershell -NoProfile -ExecutionPolicy Bypass -File '$dir/lib/clicktest/win/Clicktest.ps1' $*; exit \$LASTEXITCODE" || status=$?
  fi
  ssh_exec "$target" "Remove-Item -Recurse -Force '$dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  return "$status"
}

# _engine_ps_restore TARGET REPO_DIR WAIT_FLAG FORCE_FLAG
# The engine says whether the Target is ready (0), busy (6) or needs a
# reboot (10). On 10 this reboots it and waits for it to come back ready.
_engine_ps_restore() {
  local target="$1" repo_dir="$2" wait_flag="$3" force_flag="$4"
  if [[ "$target" == "local" ]]; then
    echo "clicktest restore is for an ssh:// Target: a local session has no Remote Desktop session to restore." >&2
    exit 5
  fi
  if [[ -n "$wait_flag" ]] && ! validate_wait_minutes "$wait_flag"; then
    echo "Malformed --wait: '$wait_flag'. It must be a positive whole number of minutes." >&2
    exit 5
  fi
  local force="" status=0
  [[ "$force_flag" == "true" ]] && force="-Force"
  _engine_ps_ssh_engine "$target" "$repo_dir" restore -Target "'$target'" $force || status=$?
  case "$status" in
    0 | 6) exit "$status" ;;
    10) ;;
    *)
      echo "Could not reach the Target at '$target'." >&2
      exit 3
      ;;
  esac
  _engine_ps_reboot_and_wait "$target" "$repo_dir" $((${wait_flag:-$ENGINE_PS_RESTORE_WAIT_MINUTES} * 60))
  exit $?
}

# _engine_ps_reboot_and_wait TARGET REPO_DIR LIMIT_SECONDS
# Reboots TARGET, waits for SSH to stop answering (at most two minutes),
# then runs the Readiness check every 15 seconds until it passes: auto-logon
# takes a while after boot. Returns 0 when ready, 3 at LIMIT_SECONDS.
# The clock, the sleep and both probes are functions, so tests can fake them.
_engine_ps_reboot_and_wait() {
  local target="$1" repo_dir="$2" limit="$3"
  echo "Rebooting the Target at '$target'..."
  ssh_exec "$target" 'shutdown.exe /r /t 0 /f /c "clicktest restore: the Desktop session was not ready"' >/dev/null 2>&1 || true
  local start
  start="$(_engine_ps_now)"
  while _engine_ps_ssh_answers "$target" && (($(_engine_ps_now) - start < 120)); do
    _engine_ps_sleep 5
  done
  echo "The Target is restarting. Waiting up to $((limit / 60)) minutes for it to be ready..."
  local report="" elapsed
  while true; do
    elapsed=$(($(_engine_ps_now) - start))
    if report="$(_engine_ps_check_once "$target" "$repo_dir" 2>&1)"; then
      echo "Target is ready after ${elapsed}s:"
      echo "$report"
      return 0
    fi
    if ((elapsed >= limit)); then
      echo "Target is still not ready after ${elapsed}s:" >&2
      echo "${report:-It does not answer on SSH.}" >&2
      return 3
    fi
    echo "  ${elapsed}s: not ready yet ($(_engine_ps_first_reason "$report"))"
    _engine_ps_sleep 15
  done
}

# _engine_ps_first_reason REPORT: the first reason in a check's report.
_engine_ps_first_reason() {
  local line
  while IFS= read -r line; do
    if [[ "$line" == "  - "* ]]; then
      echo "${line#  - }"
      return
    fi
  done <<< "$1"
  echo "no answer on SSH"
}

_engine_ps_now() { date -u +%s; }
_engine_ps_sleep() { sleep "$1"; }
_engine_ps_ssh_answers() { ssh_exec "$1" "exit 0" >/dev/null 2>&1; }
_engine_ps_check_once() { _engine_ps_ssh_engine "$1" "$2" check -Target "'$1'"; }


# _engine_ps_ssh_run TARGET REPO_DIR TIMEOUT_FLAG WAIT_FLAG
# Sends the pushed commit into C:/clicktest/runs/<run-id>/src, runs the
# engine from there, copies its Evidence back and removes the run folder.
_engine_ps_ssh_run() {
  local target="$1" repo_dir="$2" timeout_flag="$3" wait_flag="$4"
  if [[ -n "$timeout_flag" ]] && ! validate_timeout_seconds "$timeout_flag"; then
    echo "Malformed --timeout: '$timeout_flag'. It must be a positive whole number of seconds." >&2
    exit 5
  fi
  if [[ -n "$wait_flag" ]] && ! validate_wait_minutes "$wait_flag"; then
    echo "Malformed --wait: '$wait_flag'. It must be a positive whole number of minutes." >&2
    exit 5
  fi
  if git_tree_is_dirty "$repo_dir"; then
    echo "The working tree is dirty. 'clicktest run' in ssh:// mode stops before it touches the Target, so that Evidence always belongs to a known commit: commit or stash your changes first." >&2
    exit 5
  fi
  local commit
  commit="$(git -C "$repo_dir" rev-parse HEAD)"
  if ! git_commit_is_pushed "$commit" "$repo_dir"; then
    echo "Commit $commit is not pushed to origin. 'clicktest run' in ssh:// mode tests the pushed commit: push it first." >&2
    exit 5
  fi

  local run_id
  run_id="$(generate_run_id "$(git -C "$repo_dir" rev-parse --short "$commit")")"
  local run_dir="$RUN_REMOTE_BASE_DIR/$run_id"
  local src="$run_dir/src"
  local evidence_dir="$repo_dir/evidence/$run_id"

  # Until the run ends normally, any exit (Ctrl-C, a killed client) stops it
  # on the Target, so it does not hold the lock until it goes stale. The
  # trap reads globals: whether it still sees locals differs by bash version.
  _ENGINE_PS_TARGET="$target"
  _ENGINE_PS_RUN_ID="$run_id"
  _ENGINE_PS_RUN_DIR="$run_dir"
  trap '_engine_ps_stop_run' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  local status=255
  if ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$src' | Out-Null" >/dev/null &&
    (git -C "$repo_dir" archive --format=tar "$commit" | ssh_send_archive "$target" "$src"); then
    status=0
    ssh_exec "$target" "$(_engine_ps_environment)powershell -NoProfile -ExecutionPolicy Bypass -File '$src/lib/clicktest/win/Clicktest.ps1' run -SourceDir '$src' -Target '$target' -RunId '$run_id' -Caller '$(caller_identity)'${timeout_flag:+ -Timeout $timeout_flag}${wait_flag:+ -Wait $wait_flag}; exit \$LASTEXITCODE" || status=$?
    mkdir -p "$repo_dir/evidence"
    scp_fetch_evidence "$target" "$src/evidence/$run_id" "$repo_dir/evidence/" >/dev/null 2>&1 || true
  fi
  ssh_exec "$target" "Remove-Item -Recurse -Force '$run_dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  trap - EXIT INT TERM

  # 0 to 6 come from the engine; anything else is ssh failing.
  if [[ "$status" -gt 6 ]]; then
    mkdir -p "$evidence_dir"
    echo "Could not reach the Target at '$target'." | tee "$evidence_dir/not-ready.txt" >&2
    echo "exit-code: 3" > "$evidence_dir/exit-code"
    echo "Evidence: evidence/$run_id"
    exit 3
  fi
  exit "$status"
}

# _engine_ps_stop_run
# The EXIT trap of an ssh:// run: ends the run's engine, steps and tasks and
# releases its lock (Clicktest.ps1 stop), then removes its run folder.
_engine_ps_stop_run() {
  trap '' INT TERM
  echo "Interrupted: stopping run $_ENGINE_PS_RUN_ID on the Target." >&2
  local engine="$_ENGINE_PS_RUN_DIR/src/lib/clicktest/win/Clicktest.ps1"
  ssh_exec "$_ENGINE_PS_TARGET" "if (Test-Path '$engine') { powershell -NoProfile -ExecutionPolicy Bypass -File '$engine' stop -RunId '$_ENGINE_PS_RUN_ID' }" >/dev/null 2>&1 || true
  ssh_exec "$_ENGINE_PS_TARGET" "Remove-Item -Recurse -Force '$_ENGINE_PS_RUN_DIR' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
}

# _engine_ps_environment
# PowerShell assignments for what this side's clicktest.config and
# environment name, so an environment override reaches the Target too.
_engine_ps_environment() {
  local key value quote="'"
  for key in CLICKTEST_SOLUTION CLICKTEST_PROJECT CLICKTEST_FILTER; do
    value="${!key:-}"
    [[ -n "$value" ]] && printf "\$env:%s='%s'; " "$key" "${value//$quote/$quote$quote}"
  done
}
