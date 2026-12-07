#!/usr/bin/env bash
# The client side of the PowerShell engine (lib/clicktest/win), which
# CLICKTEST_ENGINE=ps selects for check and run. It decides where the engine
# runs and carries the code there and the Evidence back; the engine does the
# rest. Needs common.sh, run.sh and lock.sh sourced.

# engine_ps SUBCOMMAND TARGET_FLAG TIMEOUT_FLAG WAIT_FLAG
# Runs check or run on the PowerShell engine and exits with its exit code.
engine_ps() {
  local subcommand="$1" target_flag="$2" timeout_flag="$3" wait_flag="$4"
  local repo_dir
  repo_dir="$(cd "$CLICKTEST_LIB_DIR/../.." && pwd)"

  local target
  target="$(resolve_target "$target_flag")" || exit $?
  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi

  if [[ "$target" == "local" ]]; then
    local options=()
    if [[ "$subcommand" == "run" ]]; then
      [[ -n "$timeout_flag" ]] && options+=(-Timeout "$timeout_flag")
      [[ -n "$wait_flag" ]] && options+=(-Wait "$wait_flag")
    fi
    local shell="powershell"
    command -v powershell >/dev/null 2>&1 || shell="pwsh"
    "$shell" -NoProfile -ExecutionPolicy Bypass -File "$CLICKTEST_LIB_DIR/win/Clicktest.ps1" "$subcommand" \
      -SourceDir "$repo_dir" -Target local ${options[@]+"${options[@]}"}
    exit $?
  fi

  if [[ "$subcommand" == "check" ]]; then
    _engine_ps_ssh_check "$target" "$repo_dir"
  else
    _engine_ps_ssh_run "$target" "$repo_dir" "$timeout_flag" "$wait_flag"
  fi
}

# _engine_ps_ssh_check TARGET REPO_DIR
# Sends the engine from the working tree to a folder of its own, runs check
# there, and removes the folder. Needs no commit.
_engine_ps_ssh_check() {
  local target="$1" repo_dir="$2"
  local dir
  dir="$RUN_REMOTE_BASE_DIR/check-$(date -u +%Y%m%dT%H%M%SZ)-$(run_id_random_suffix)"
  local status=255
  if ssh_exec "$target" "New-Item -ItemType Directory -Force -Path '$dir' | Out-Null" >/dev/null &&
    (COPYFILE_DISABLE=1 tar -cf - -C "$repo_dir" lib/clicktest/win | ssh_send_archive "$target" "$dir"); then
    status=0
    ssh_exec "$target" "powershell -NoProfile -ExecutionPolicy Bypass -File '$dir/lib/clicktest/win/Clicktest.ps1' check -Target '$target'; exit \$LASTEXITCODE" || status=$?
  fi
  ssh_exec "$target" "Remove-Item -Recurse -Force '$dir' -ErrorAction SilentlyContinue" >/dev/null 2>&1 || true
  if [[ "$status" -ne 0 && "$status" -ne 3 ]]; then
    echo "Could not reach the Target at '$target'." >&2
    exit 3
  fi
  exit "$status"
}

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
