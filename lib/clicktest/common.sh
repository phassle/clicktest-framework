#!/usr/bin/env bash
# Shared helpers for the clicktest command: the Target address,
# clicktest.config, and the only functions that call ssh, scp or PowerShell.

# validate_address ADDRESS
# Succeeds when ADDRESS is exactly "local" or "ssh://user@host[:port]".
validate_address() {
  local address="$1"
  [[ "$address" == "local" ]] && return 0
  [[ "$address" =~ ^ssh://[A-Za-z0-9._-]+@[A-Za-z0-9.-]+(:[0-9]+)?$ ]] && return 0
  return 1
}

# resolve_target TARGET_FLAG
# Prints the Target address. TARGET_FLAG (the --target value) wins over
# $CLICKTEST_TARGET. Exits 5 when neither is set.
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
# Exports the CLICKTEST_<NAME>=value lines in FILE. A variable that is already
# set keeps its value, so the environment wins. A missing file is fine.
load_clicktest_config() {
  local file="$1" line key
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ "$line" =~ ^(CLICKTEST_[A-Z0-9_]+)=(.*)$ ]] || continue
    key="${BASH_REMATCH[1]}"
    [[ -n "${!key:-}" ]] || export "$key=${BASH_REMATCH[2]}"
  done < "$file"
}

# --- Remote execution ---
# Everything else reaches the Target through these functions, so tests can
# replace them and run without a Target. Over ssh they assume the Target's
# default SSH shell is Windows PowerShell (infra/azure/bootstrap.ps1 sets it).

# parse_ssh_target TARGET
# Splits "ssh://user@host[:port]" into the globals SSH_USER, SSH_HOST and
# SSH_PORT (default 22). Not for "local".
parse_ssh_target() {
  local address="${1#ssh://}"
  local hostport="${address#*@}"
  SSH_USER="${address%%@*}"
  SSH_HOST="${hostport%%:*}"
  SSH_PORT="22"
  [[ "$hostport" == *:* ]] && SSH_PORT="${hostport##*:}"
}

# ssh_exec TARGET REMOTE_COMMAND
# Runs a one-line PowerShell command on TARGET and returns its exit status.
# For "local" it uses powershell, or pwsh when powershell is not installed.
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
# Like ssh_exec, but sends SCRIPT_TEXT over stdin, so a long script needs no
# command-line quoting. Over ssh it asks for "powershell" (Windows PowerShell
# 5.1), which every Windows machine has. pwsh (PowerShell 7) may be missing.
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
# Writes CONTENT to REMOTE_PATH on TARGET. CONTENT also travels over stdin.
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
# Extracts the tar archive on stdin into REMOTE_DIR on TARGET. The Run command
# sends the commit this way (git archive), so the Target needs no GitHub
# credentials. See docs/adr/0003-run-over-ssh.md. ssh:// only.
ssh_send_archive() {
  local target="$1" remote_dir="$2"
  parse_ssh_target "$target"
  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$SSH_USER@$SSH_HOST" "tar -xf - -C '$remote_dir'"
}

# scp_fetch_evidence TARGET REMOTE_PATH LOCAL_PATH
# Copies a file or directory from TARGET to LOCAL_PATH. ssh:// only.
scp_fetch_evidence() {
  local target="$1" remote_path="$2" local_path="$3"
  parse_ssh_target "$target"
  scp -o BatchMode=yes -o ConnectTimeout=10 -P "$SSH_PORT" -r "$SSH_USER@$SSH_HOST:$remote_path" "$local_path"
}
