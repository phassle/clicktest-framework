#!/usr/bin/env bash
# The setup doctor: reports what this machine and checkout have in place for
# running Click tests, one line per check, and which way each serves:
#   local  ./clicktest run --target local, on a Windows desktop (Way A)
#   ssh    ./clicktest run --target ssh://user@host, against a Target (Way B, C)
#
# Read-only: it changes nothing and prints no secret, token, account name,
# subscription id, IP address, Target host or app start argument. It uses
# the network only with --reach (one ssh login attempt in BatchMode, so it
# never prompts).
#
# Every line starts with a four-character tag:
#   OK     in place
#   MISS   not in place; the line says which way needs it and the fix
#   BAD    present but wrong (a malformed address, a file that does not exist)
#   INFO   worth knowing, never a blocker
# The last line starts with SUMMARY and names the ways this machine is ready for.
#
# It calls only uname and the tools it checks, found on PATH, so tests can
# put fakes there. Runs on macOS, Linux and Git Bash on Windows (bash 3.2+).
set -uo pipefail

usage() {
  printf '%s\n' \
    "Usage: doctor.sh [--reach] [--require local|ssh] [--root <dir>]" \
    "" \
    "  --reach            also check that the ssh:// Target in CLICKTEST_TARGET" \
    "                     answers within 5 seconds (ssh BatchMode, no prompt)" \
    "  --require <way>    exit 1 when something that way needs is missing" \
    "                     (without it the doctor exits 0: it reports, it does not judge)" \
    "  --root <dir>       the checkout to check (default: the git top level, or the" \
    "                     current folder)"
}

reach=false
require=""
root=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --reach) reach=true; shift ;;
    --require)
      require="${2:-}"
      [[ "$require" == "local" || "$require" == "ssh" ]] || { echo "--require takes local or ssh." >&2; exit 2; }
      shift 2 ;;
    --root)
      root="${2:-}"
      [[ -n "$root" ]] || { echo "--root takes a folder." >&2; exit 2; }
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1; }

line() { printf '%-4s %s\n' "$1" "$2"; }

# What each way still lacks, as a comma-separated list of check names.
local_missing=""
ssh_missing=""
needs() {
  # needs WAYS NAME: records NAME as missing for each way in WAYS (local, ssh, both).
  case "$1" in
    local) local_missing="${local_missing:+$local_missing, }$2" ;;
    ssh) ssh_missing="${ssh_missing:+$ssh_missing, }$2" ;;
    both)
      local_missing="${local_missing:+$local_missing, }$2"
      ssh_missing="${ssh_missing:+$ssh_missing, }$2" ;;
  esac
}

# --- The operating system ---

os=""
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) os=windows; line OK "os Windows (Git Bash)" ;;
  Darwin) os=macos; line OK "os macOS" ;;
  Linux) os=linux; line OK "os Linux" ;;
  *) os=other; line INFO "os not recognised: the tutorial covers Windows (Git Bash) and macOS" ;;
esac
line INFO "bash $BASH_VERSION"
if [[ "$os" != "windows" ]]; then
  line MISS "os Windows   (local: --target local needs a Windows desktop)   fix: use an ssh:// Target (tutorial Part 3)"
  needs local "Windows"
fi

# install_hint TOOL: the install command for this OS, from docs/tutorial.md 1.1 and 3.1.
install_hint() {
  case "$os:$1" in
    windows:git) echo "winget install --id Git.Git --exact" ;;
    windows:dotnet) echo "winget install --id Microsoft.DotNet.SDK.10 --exact" ;;
    windows:gh) echo "winget install --id GitHub.cli --exact" ;;
    windows:az) echo "winget install --id Microsoft.AzureCLI --exact" ;;
    windows:tailscale) echo "winget install --id Tailscale.Tailscale --exact" ;;
    windows:ssh) echo "use Git Bash's ssh: winget install --id Git.Git --exact" ;;
    macos:git) echo "brew install git" ;;
    macos:dotnet) echo "brew install --cask dotnet-sdk@10" ;;
    macos:gh) echo "brew install gh" ;;
    macos:az) echo "brew install azure-cli" ;;
    macos:tailscale) echo "brew install --cask tailscale" ;;
    macos:ssh) echo "ssh ships with macOS: check PATH" ;;
    *) echo "install $1 with your package manager (the tutorial covers Windows and macOS)" ;;
  esac
}

# --- git, .NET 10, gh ---

if have git; then
  version="$(git --version 2>/dev/null)"
  line OK "git ${version#git version }"
else
  line MISS "git   (every way)   fix: $(install_hint git)"
  needs both git
fi

if have dotnet; then
  sdk10="" others="" newer=false
  while IFS= read -r sdk; do
    sdk="${sdk%% *}"
    [[ -n "$sdk" ]] || continue
    if [[ "$sdk" == 10.* ]]; then
      sdk10="$sdk"
    else
      others="${others:+$others, }$sdk"
      [[ "${sdk%%.*}" =~ ^[0-9]+$ && "${sdk%%.*}" -gt 10 ]] && newer=true
    fi
  done < <(dotnet --list-sdks 2>/dev/null)
  if [[ -n "$sdk10" ]]; then
    line OK "dotnet $sdk10"
  else
    fix="$(install_hint dotnet)"
    if [[ "$os" != "windows" && "$newer" == true ]]; then
      fix="put DOTNET_ROLL_FORWARD=Major in front of dotnet run and dotnet test (tutorial 3.1)"
    fi
    line MISS "dotnet 10 SDK, found only ${others:-none}   (local: builds the app; ssh: only for unit tests and the evidence page)   fix: $fix"
    needs local "dotnet 10"
  fi
else
  line MISS "dotnet 10 SDK   (local: builds the app; ssh: only for unit tests and the evidence page)   fix: $(install_hint dotnet)"
  needs local "dotnet 10"
fi

if have gh; then
  if gh auth status >/dev/null 2>&1; then
    line OK "gh logged in"
  else
    line MISS "gh login   (clone, push, pull requests)   fix: gh auth login   (the person logs in)"
  fi
else
  line MISS "gh   (clone, push, pull requests)   fix: $(install_hint gh)"
fi

# --- Windows: the Desktop session ---

if [[ "$os" == "windows" ]]; then
  if [[ -n "${SSH_CONNECTION:-}" ]]; then
    line INFO "desktop: this shell came in over SSH; --target local reaches the Desktop session through a scheduled task while someone is logged on to it (./clicktest check --target local tells); ssh://agent@localhost also works, and also requires a clean tree and a pushed commit (tutorial Part 6)"
  elif [[ "${SESSIONNAME:-}" == "Console" ]]; then
    line INFO "desktop: console session; bash cannot tell whether the screen is locked: ./clicktest check --target local tells"
  elif [[ "${SESSIONNAME:-}" == RDP-* ]]; then
    line INFO "desktop: Remote Desktop session; leave it with 'Disconnect to console' (tutorial 4.4); bash cannot tell whether the screen is locked"
  else
    line INFO "desktop: bash cannot tell whether this is a Desktop session; ./clicktest check --target local tells"
  fi
fi

# --- ssh and the key ---

if have ssh; then
  line OK "ssh"
else
  line MISS "ssh   (ssh)   fix: $(install_hint ssh)"
  needs ssh ssh
fi

key_found=false
for key in "$HOME"/.ssh/*.pub; do
  [[ -f "$key" ]] && key_found=true && break
done
if [[ "$key_found" == true ]]; then
  line OK "ssh-key a public key is in ~/.ssh"
else
  line MISS 'ssh-key   (ssh: the Target allows SSH by key only)   fix: ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""   (tutorial 3.2)'
  needs ssh "ssh-key"
fi

# --- Azure and Tailscale: to create, start and reach an Azure Target ---

if have az; then
  if az account show >/dev/null 2>&1; then
    line OK "az logged in"
  else
    line MISS "az login   (an Azure Target: create and start it)   fix: az login   (the person logs in)"
  fi
else
  line MISS "az   (an Azure Target: create and start it)   fix: $(install_hint az)"
fi

tailscale_bin=""
if have tailscale; then
  tailscale_bin="tailscale"
elif [[ "$os" == "macos" && -x "${DOCTOR_TAILSCALE_APP:-/Applications/Tailscale.app/Contents/MacOS/Tailscale}" ]]; then
  tailscale_bin="${DOCTOR_TAILSCALE_APP:-/Applications/Tailscale.app/Contents/MacOS/Tailscale}"
fi
if [[ -n "$tailscale_bin" ]]; then
  if "$tailscale_bin" status >/dev/null 2>&1; then
    line OK "tailscale connected"
  else
    line MISS "tailscale connected   (an Azure Target reached over Tailscale)   fix: sign in from the Tailscale menu bar or tray icon   (the person signs in)"
  fi
else
  line MISS "tailscale   (an Azure Target reached over Tailscale)   fix: $(install_hint tailscale)"
fi

# --- CLICKTEST_TARGET ---

# The same rule as validate_address in lib/clicktest/client.sh (a test keeps
# them in step). Copied, not sourced, so the doctor also runs in a repo that
# has no Run command yet.
target="${CLICKTEST_TARGET:-}"
if [[ -z "$target" ]]; then
  line MISS "CLICKTEST_TARGET   (ssh: names the Target; local can pass --target local)   fix: export CLICKTEST_TARGET=ssh://agent@<vm> in ~/.zshrc or ~/.bashrc (tutorial 4.3)"
  needs ssh CLICKTEST_TARGET
elif [[ "$target" == "local" ]]; then
  line OK "CLICKTEST_TARGET local"
  needs ssh "CLICKTEST_TARGET ssh://"
elif [[ "$target" =~ ^ssh://([A-Za-z0-9._-]+)@([A-Za-z0-9.-]+)(:([0-9]+))?$ ]]; then
  ssh_user="${BASH_REMATCH[1]}"
  ssh_host="${BASH_REMATCH[2]}"
  ssh_port="${BASH_REMATCH[4]:-22}"
  line OK "CLICKTEST_TARGET ssh:// (a valid address; not printed)"
  if [[ "$reach" == true ]]; then
    if ! have ssh; then
      line MISS "reach: no ssh to try with"
      needs ssh reach
    elif ssh -o BatchMode=yes -o ConnectTimeout=5 -p "$ssh_port" "$ssh_user@$ssh_host" "exit 0" </dev/null >/dev/null 2>&1; then
      line OK "reach the Target answers on SSH"
    else
      line MISS "reach   (ssh: the Target did not answer within 5 seconds: stopped, Tailscale off, or its host key not yet accepted)   fix: infra/azure/start-vm.sh <vm> --check (tutorial 4.1)"
      needs ssh reach
    fi
  fi
else
  line BAD "CLICKTEST_TARGET is not 'local' or 'ssh://user@host[:port]' (not printed)   fix: tutorial 4.3"
  needs ssh "CLICKTEST_TARGET"
fi

# --- The checkout: the Run command and clicktest.config ---

if [[ -z "$root" ]]; then
  if have git && root="$(git rev-parse --show-toplevel 2>/dev/null)" && [[ -n "$root" ]]; then
    :
  else
    root="$PWD"
  fi
fi

if [[ -x "$root/clicktest" && -d "$root/lib/clicktest" ]]; then
  line OK "run-command ./clicktest and lib/clicktest/"
else
  line MISS "run-command   (every way: ./clicktest and lib/clicktest/ are not in this checkout)   fix: bash tools/install.sh <this repo> --app-project <app .csproj>, from a clone of clicktest-framework (tutorial 7.1)"
  needs both run-command
fi

config="$root/clicktest.config"
if [[ ! -f "$config" ]]; then
  line MISS "clicktest.config   (every way: names what is built and tested)   fix: tools/install.sh from clicktest-framework writes it (tutorial 7.1; docs/run-command.md)"
  needs both clicktest.config
fi

# config_value NAME: prints NAME's value, the environment winning over the
# file, as the engine reads clicktest.config.
config_value() {
  local name="$1" value="${!1:-}" file_line
  if [[ -n "$value" ]]; then
    printf '%s' "$value"
    return
  fi
  [[ -f "$config" ]] || return 0
  while IFS= read -r file_line || [[ -n "$file_line" ]]; do
    file_line="${file_line%$'\r'}"
    if [[ "$file_line" == "$name="* ]]; then
      value="${file_line#"$name"=}"
    fi
  done <"$config"
  printf '%s' "$value"
}

for name in CLICKTEST_SOLUTION CLICKTEST_PROJECT CLICKTEST_FILTER CLICKTEST_APP_EXE; do
  value="$(config_value "$name")"
  source_note=""
  [[ -n "${!name:-}" ]] && source_note=" (from the environment)"
  if [[ -z "$value" ]]; then
    if [[ "$name" == "CLICKTEST_APP_EXE" ]]; then
      line INFO "$name is not set: the explore scripts of the click-test skill need it"
    else
      line MISS "$name   (every way)   fix: set it in clicktest.config (docs/run-command.md)"
      needs both "$name"
    fi
    continue
  fi
  case "$name" in
    CLICKTEST_FILTER) line OK "$name $value$source_note" ;;
    CLICKTEST_APP_EXE)
      if [[ -f "$root/$value" ]]; then
        line INFO "$name built: $value$source_note"
      else
        line INFO "$name $value$source_note: not built yet (it exists only after a build)"
      fi ;;
    *)
      if [[ -f "$root/$value" ]]; then
        line OK "$name $value$source_note"
      else
        line BAD "$name $value$source_note does not exist in this checkout   fix: correct the path in clicktest.config"
        needs both "$name"
      fi ;;
  esac
done

# Optional: what explore start passes the app when nothing follows --.
# Only whether it is set: start arguments can hold a secret.
value="$(config_value CLICKTEST_APP_ARGS)"
source_note=""
[[ -n "${CLICKTEST_APP_ARGS:-}" ]] && source_note=" (from the environment)"
if [[ -z "$value" ]]; then
  line INFO "CLICKTEST_APP_ARGS is not set: explore start gives the app only the arguments after --"
else
  line INFO "CLICKTEST_APP_ARGS is set$source_note"
fi

# --- Summary ---

summary_part() {
  if [[ -z "$2" ]]; then
    printf '%s: ready' "$1"
  else
    printf '%s: not ready (missing: %s)' "$1" "$2"
  fi
}
reach_note=""
[[ "$reach" == true ]] || reach_note=" (reachability not checked: add --reach)"
echo "SUMMARY $(summary_part local "$local_missing") | $(summary_part ssh "$ssh_missing")$reach_note"

case "$require" in
  local) [[ -z "$local_missing" ]] || exit 1 ;;
  ssh) [[ -z "$ssh_missing" ]] || exit 1 ;;
esac
exit 0
