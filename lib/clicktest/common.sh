#!/usr/bin/env bash
# Shared helpers for the clicktest command: address parsing and target
# resolution. Pure functions, with no network or process calls, so they are
# unit-tested directly (see tests/clicktest/common_test.sh).

# validate_address ADDRESS
# Returns success when ADDRESS is exactly "local" or "ssh://user@host[:port]".
# Per the Spec ("The Run command"), this is the only grammar a Target address
# may take.
validate_address() {
  local address="$1"
  [[ "$address" == "local" ]] && return 0
  [[ "$address" =~ ^ssh://[A-Za-z0-9._-]+@[A-Za-z0-9.-]+(:[0-9]+)?$ ]] && return 0
  return 1
}

# resolve_target TARGET_FLAG
# Resolves the Target address: TARGET_FLAG (the --target value, empty string
# if not given) wins over $CLICKTEST_TARGET. Exits 5 (the call is wrong) with
# an error naming both ways to give a Target when neither is set, per the
# Spec's acceptance criteria.
resolve_target() {
  local target_flag="$1"
  if [[ -n "$target_flag" ]]; then
    echo "$target_flag"
    return 0
  fi
  if [[ -n "${CLICKTEST_TARGET:-}" ]]; then
    echo "$CLICKTEST_TARGET"
    return 0
  fi
  echo "No Target given. Pass --target or set the CLICKTEST_TARGET environment variable." \
    "The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
  exit 5
}

# load_clicktest_config FILE
# Reads CLICKTEST_<NAME>=value lines from FILE (the repo's clicktest.config)
# into the environment. A variable that is already set keeps its value, so
# the caller's environment wins over the file. Other lines are ignored, and
# so is a missing file.
load_clicktest_config() {
  local file="$1" line key
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ "$line" =~ ^(CLICKTEST_[A-Z_]+)=(.*)$ ]] || continue
    key="${BASH_REMATCH[1]}"
    [[ -n "${!key:-}" ]] || export "$key=${BASH_REMATCH[2]}"
  done < "$file"
}

# --- Shared remote-execution primitives --------------------------------
# Used by check.sh's run_probe and by run.sh's build/test/evidence steps.
# Every one of these is the one place that touches ssh/scp/pwsh; nothing
# else in this directory does, which is what lets the rest be unit-tested
# without a Target (see tests/clicktest/*_test.sh, which fake these out the
# same way check_test.sh already fakes run_probe).

# parse_ssh_target TARGET
# Splits "ssh://user@host[:port]" into the globals SSH_USER, SSH_HOST and
# SSH_PORT (default 22). Call only once TARGET is known not to be "local".
parse_ssh_target() {
  local address="${1#ssh://}"
  local hostport="${address#*@}"
  SSH_USER="${address%%@*}"
  SSH_HOST="${hostport%%:*}"
  SSH_PORT="22"
  [[ "$hostport" == *:* ]] && SSH_PORT="${hostport##*:}"
}

# ssh_exec TARGET REMOTE_COMMAND
# Runs REMOTE_COMMAND (a string that already fits as a single remote-shell
# invocation, e.g. "schtasks /run /tn foo") against TARGET ("local" or
# "ssh://user@host[:port]"), printing its combined stdout/stderr and
# returning its exit status.
ssh_exec() {
  local target="$1" remote_command="$2"
  if [[ "$target" == "local" ]]; then
    local shell="powershell"
    command -v powershell >/dev/null 2>&1 || shell="pwsh"
    "$shell" -NoProfile -NonInteractive -Command "$remote_command"
    return $?
  fi
  parse_ssh_target "$target"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" "$remote_command"
}

# ssh_exec_script TARGET SCRIPT_TEXT
# Like ssh_exec, but SCRIPT_TEXT is sent over stdin and run with
# Invoke-Expression, for scripts too long or quote-heavy to pass as a single
# -Command argument. Windows PowerShell 5.1 (the Target's default SSH shell)
# ships with every Windows machine; PowerShell 7 (pwsh) does not, so this
# targets "powershell" over ssh and falls back to "pwsh" only for "local".
ssh_exec_script() {
  local target="$1" script_text="$2"
  local run_stdin='[Console]::In.ReadToEnd() | Invoke-Expression'
  if [[ "$target" == "local" ]]; then
    local shell="powershell"
    command -v powershell >/dev/null 2>&1 || shell="pwsh"
    "$shell" -NoProfile -NonInteractive -Command "$run_stdin" <<< "$script_text"
    return $?
  fi
  parse_ssh_target "$target"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" \
    "powershell -NoProfile -NonInteractive -Command \"$run_stdin\"" <<< "$script_text"
}

# ssh_write_remote_file TARGET REMOTE_PATH CONTENT
# Writes CONTENT (text) to REMOTE_PATH on TARGET, over stdin (the same
# quoting-safe trick as ssh_exec_script, instead of embedding CONTENT in a
# command-line argument).
ssh_write_remote_file() {
  local target="$1" remote_path="$2" content="$3"
  local write_cmd="Set-Content -LiteralPath '$remote_path' -Value ([Console]::In.ReadToEnd()) -NoNewline"
  if [[ "$target" == "local" ]]; then
    local shell="powershell"
    command -v powershell >/dev/null 2>&1 || shell="pwsh"
    "$shell" -NoProfile -NonInteractive -Command "$write_cmd" <<< "$content"
    return $?
  fi
  parse_ssh_target "$target"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" \
    "powershell -NoProfile -NonInteractive -Command \"$write_cmd\"" <<< "$content"
}

# ssh_send_archive TARGET REMOTE_DIR
# Reads a tar archive from stdin and extracts it into REMOTE_DIR on TARGET.
# This is the Spec's named fallback for the ssh:// fetch ("send the commit
# with git archive over SSH"), used by run.sh unconditionally: in the
# environment this was built in, SSH agent forwarding could not be verified
# as working (no running ssh-agent, and this Mac's default key is not
# accepted by GitHub) -- see docs/adr/0003-run-over-ssh.md. Only ssh:// mode
# needs this, so there is no "local" branch here.
ssh_send_archive() {
  local target="$1" remote_dir="$2"
  parse_ssh_target "$target"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" "tar -xf - -C '$remote_dir'"
}

# scp_fetch_evidence TARGET REMOTE_PATH LOCAL_PATH
# Copies REMOTE_PATH (a file or a directory) from TARGET down to LOCAL_PATH,
# over the same ssh connection and credentials as every other call above.
scp_fetch_evidence() {
  local target="$1" remote_path="$2" local_path="$3"
  parse_ssh_target "$target"
  scp -o BatchMode=yes -o ConnectTimeout=10 -P "$SSH_PORT" -r "$SSH_USER@$SSH_HOST:$remote_path" "$local_path"
}
