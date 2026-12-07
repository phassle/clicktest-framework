#!/usr/bin/env bash
# Unit tests for .agents/skills/setup-clicktest/scripts/doctor.sh, the
# read-only report the setup-clicktest skill starts from. Every command the
# doctor calls (uname, git, dotnet, gh, az, ssh, tailscale) is a fake on a
# PATH that holds nothing else, so a missing fake is a missing tool. HOME is
# a temp folder, so the SSH key check sees only the fake key. No network.
# Run with:
#   bash tests/clicktest/setup_doctor_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
doctor="$repo_root/.agents/skills/setup-clicktest/scripts/doctor.sh"
bash_bin="$(command -v bash)"

failures=0
tests_run=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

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
    echo "  actual:"
    printf '%s\n' "$haystack" | sed 's/^/    /'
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
    echo "  expected not to contain: $needle"
    failures=$((failures + 1))
  else
    echo "PASS: $message"
  fi
}

# Words the fakes print that must never reach the doctor's output.
SECRET_ACCOUNT="octo-secret-account"
SECRET_ID="0badc0de-1111-2222-3333-444455556666"
SECRET_IP="100.101.102.103"
SECRET_KEY="AAAAC3NzaSECRETKEYMATERIAL"

# fake NAME BODY: writes an executable fake command into the fake bin.
fake() {
  printf '#!%s\n%s\n' "$bash_bin" "$2" >"$bin/$1"
  chmod +x "$bin/$1"
}

# setup [os]: a fresh fake machine where everything is in place. os is the
# uname -s answer: Darwin (default), Linux or MINGW64_NT-10.0.
setup() {
  local os="${1:-Darwin}"
  rm -rf "$work/case"
  mkdir -p "$work/case/bin" "$work/case/home/.ssh" "$work/case/repo/lib/clicktest" \
    "$work/case/repo/tests/App.ClickTests"
  bin="$work/case/bin"
  home="$work/case/home"
  root="$work/case/repo"
  fake uname "echo '$os'"
  fake git "echo 'git version 2.47.1'"
  fake dotnet "printf '8.0.404 [/usr/share/dotnet/sdk]\n10.0.100 [/usr/share/dotnet/sdk]\n'"
  fake gh "echo 'github.com: Logged in to github.com account $SECRET_ACCOUNT (keyring)' >&2; exit 0"
  fake az "echo '{\"id\": \"$SECRET_ID\", \"user\": {\"name\": \"$SECRET_ACCOUNT@example.test\"}}'; exit 0"
  fake ssh "echo \"\$*\" >>'$work/case/ssh.log'; echo 'Warning: Permanently added $SECRET_IP' >&2; exit 0"
  fake tailscale "echo '$SECRET_IP  $SECRET_ACCOUNT-laptop  $SECRET_ACCOUNT@  macOS  -'; exit 0"
  echo "ssh-ed25519 $SECRET_KEY $SECRET_ACCOUNT@laptop" >"$home/.ssh/id_ed25519.pub"
  printf '#!/usr/bin/env bash\n' >"$root/clicktest"
  chmod +x "$root/clicktest"
  touch "$root/lib/clicktest/client.sh" "$root/App.sln" "$root/tests/App.ClickTests/App.ClickTests.csproj"
  cat >"$root/clicktest.config" <<'EOF'
# a comment
CLICKTEST_SOLUTION=App.sln
CLICKTEST_PROJECT=tests/App.ClickTests/App.ClickTests.csproj
CLICKTEST_FILTER=FullyQualifiedName~App.ClickTests
CLICKTEST_APP_EXE=src/App/bin/Release/net10.0-windows/App.exe
EOF
  target="ssh://agent@vm-test-01"
  extra_env=()
}

# run_doctor ARGS...: runs the doctor on the fake machine; sets out and status.
run_doctor() {
  out="$(env -i PATH="$bin" HOME="$home" CLICKTEST_TARGET="$target" \
    DOCTOR_TAILSCALE_APP="$work/no-such-app" ${extra_env[@]+"${extra_env[@]}"} \
    "$bash_bin" "$doctor" --root "$root" "$@" 2>&1)"
  status=$?
}

# --- Everything in place, on a Mac ---

setup Darwin
run_doctor
assert_eq "0" "$status" "the doctor exits 0 when it ran"
assert_contains "$out" "OK   os macOS" "names macOS"
assert_contains "$out" "INFO bash " "reports the bash version"
assert_contains "$out" "OK   git 2.47.1" "reports git and its version"
assert_contains "$out" "OK   dotnet 10.0.100" "finds the .NET 10 SDK among several"
assert_contains "$out" "OK   gh logged in" "reports gh logged in"
assert_contains "$out" "OK   ssh" "reports ssh"
assert_contains "$out" "OK   ssh-key" "reports an SSH public key"
assert_contains "$out" "OK   az logged in" "reports az logged in"
assert_contains "$out" "OK   tailscale connected" "reports tailscale connected"
assert_contains "$out" "OK   CLICKTEST_TARGET ssh://" "reports a valid ssh:// Target"
assert_contains "$out" "OK   run-command" "finds the Run command"
assert_contains "$out" "OK   CLICKTEST_SOLUTION App.sln" "finds the solution"
assert_contains "$out" "OK   CLICKTEST_PROJECT" "finds the Click test project"
assert_contains "$out" "OK   CLICKTEST_FILTER" "reports the filter"
assert_contains "$out" "INFO CLICKTEST_APP_EXE" "reports the exe as INFO only"
assert_contains "$out" "not built yet" "says the exe is not built yet"
assert_contains "$out" "SUMMARY" "ends with a summary line"
assert_contains "$(tail -1 <<<"$out")" "ssh: ready" "the summary says ssh is ready"
assert_contains "$(tail -1 <<<"$out")" "local: not ready" "the summary says local is not ready on a Mac"
assert_contains "$out" "MISS os " "local mode needs Windows: reported as missing on a Mac"

# --- Nothing secret reaches the output ---

assert_not_contains "$out" "$SECRET_ACCOUNT" "no account name in the output"
assert_not_contains "$out" "$SECRET_ID" "no subscription id in the output"
assert_not_contains "$out" "$SECRET_IP" "no IP address in the output"
assert_not_contains "$out" "$SECRET_KEY" "no SSH key in the output"
assert_not_contains "$out" "vm-test-01" "no Target host in the output"

setup Darwin
target="ssh://agent@$SECRET_IP:2222"
run_doctor --reach
assert_not_contains "$out" "$SECRET_IP" "an IP address Target is never printed, even with --reach"
assert_contains "$(cat "$work/case/ssh.log" 2>/dev/null)" "BatchMode=yes" "--reach runs ssh in BatchMode"
assert_contains "$(cat "$work/case/ssh.log" 2>/dev/null)" "ConnectTimeout=" "--reach sets a connect timeout"
assert_contains "$(cat "$work/case/ssh.log" 2>/dev/null)" "-p 2222" "--reach uses the Target's port"
assert_contains "$out" "OK   reach" "--reach reports a Target that answers"

setup Darwin
fake ssh "exit 255"
run_doctor --reach
assert_contains "$out" "MISS reach" "--reach reports a Target that does not answer"
assert_contains "$(tail -1 <<<"$out")" "ssh: not ready" "an unreachable Target makes ssh not ready with --reach"

setup Darwin
run_doctor
assert_not_contains "$out" "OK   reach" "without --reach, no reach line"
assert_contains "$(tail -1 <<<"$out")" "add --reach" "without --reach, the summary says reachability was not checked"
tests_run=$((tests_run + 1))
if [[ -f "$work/case/ssh.log" ]]; then
  echo "FAIL: ssh was called without --reach"; failures=$((failures + 1))
else
  echo "PASS: ssh was not called without --reach"
fi

# --- Nothing installed ---

setup Darwin
rm -f "$bin/git" "$bin/dotnet" "$bin/gh" "$bin/az" "$bin/ssh" "$bin/tailscale" "$home/.ssh/id_ed25519.pub"
run_doctor
assert_eq "0" "$status" "the doctor still exits 0 with nothing installed"
assert_contains "$out" "MISS git" "reports git missing"
assert_contains "$out" "brew install git" "the git fix is the brew command on a Mac"
assert_contains "$out" "brew install --cask dotnet-sdk@10" "the dotnet fix is the brew command on a Mac"
assert_contains "$out" "brew install gh" "the gh fix is the brew command on a Mac"
assert_contains "$out" "brew install azure-cli" "the az fix is the brew command on a Mac"
assert_contains "$out" "brew install --cask tailscale" "the tailscale fix is the brew command on a Mac"
assert_contains "$out" 'ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""' "the ssh-key fix is the tutorial's command"
assert_contains "$out" "MISS ssh-key" "reports no SSH key"
assert_contains "$(tail -1 <<<"$out")" "ssh: not ready" "nothing installed: ssh is not ready"

setup MINGW64_NT-10.0-26100
rm -f "$bin/git" "$bin/dotnet" "$bin/gh" "$bin/az" "$bin/tailscale"
run_doctor
assert_contains "$out" "OK   os Windows (Git Bash)" "names Windows under Git Bash"
assert_contains "$out" "winget install --id Git.Git --exact" "the git fix is the winget command on Windows"
assert_contains "$out" "winget install --id Microsoft.DotNet.SDK.10 --exact" "the dotnet fix is the winget command on Windows"
assert_contains "$out" "winget install --id GitHub.cli --exact" "the gh fix is the winget command on Windows"
assert_contains "$out" "winget install --id Microsoft.AzureCLI --exact" "the az fix is the winget command on Windows"
assert_contains "$out" "winget install --id Tailscale.Tailscale --exact" "the tailscale fix is the winget command on Windows"

setup Linux
rm -f "$bin/git"
run_doctor
assert_contains "$out" "OK   os Linux" "names Linux"
assert_contains "$out" "package manager" "on Linux the fix points at the package manager"

# --- Present but not logged in or not the right version ---

setup Darwin
fake gh "echo 'You are not logged into any GitHub hosts. $SECRET_ACCOUNT' >&2; exit 1"
fake az "echo 'Please run az login. $SECRET_ID' >&2; exit 1"
fake tailscale "echo 'Logged out. $SECRET_IP'; exit 1"
run_doctor
assert_contains "$out" "MISS gh login" "reports gh not logged in"
assert_contains "$out" "gh auth login" "names the gh login command"
assert_contains "$out" "MISS az login" "reports az not logged in"
assert_contains "$out" "az login" "names the az login command"
assert_contains "$out" "MISS tailscale connected" "reports tailscale not connected"
assert_not_contains "$out" "$SECRET_ACCOUNT" "no account name from a failed login check"
assert_not_contains "$out" "$SECRET_ID" "no id from a failed login check"
assert_not_contains "$out" "$SECRET_IP" "no address from a failed tailscale check"

setup Darwin
fake dotnet "printf '11.0.100 [/usr/local/share/dotnet/sdk]\n'"
run_doctor
assert_contains "$out" "MISS dotnet 10" "reports a missing .NET 10 SDK when only .NET 11 is there"
assert_contains "$out" "DOTNET_ROLL_FORWARD=Major" "points at the roll-forward note for a Mac with only a newer SDK"

setup Darwin
fake dotnet "printf '8.0.404 [/usr/local/share/dotnet/sdk]\n'"
run_doctor
assert_contains "$out" "MISS dotnet 10 SDK, found only 8.0.404" "reports a missing .NET 10 SDK when only .NET 8 is there"
assert_contains "$out" "brew install --cask dotnet-sdk@10" "an older SDK alone: the fix is installing .NET 10"
assert_not_contains "$out" "DOTNET_ROLL_FORWARD" "an older SDK cannot roll forward"

# --- CLICKTEST_TARGET ---

setup Darwin
target=""
run_doctor
assert_contains "$out" "MISS CLICKTEST_TARGET" "reports an unset CLICKTEST_TARGET"

setup Darwin
target="ssh://vm-without-user"
run_doctor
assert_contains "$out" "BAD  CLICKTEST_TARGET" "reports a malformed CLICKTEST_TARGET"
assert_not_contains "$out" "vm-without-user" "does not print the malformed address"
assert_contains "$(tail -1 <<<"$out")" "ssh: not ready" "a malformed Target makes ssh not ready"

setup Darwin
target="local"
run_doctor
assert_contains "$out" "CLICKTEST_TARGET local" "reports a local Target"

# The doctor's address rule is the Run command's: compare with validate_address.
# shellcheck source=../../lib/clicktest/client.sh
source "$repo_root/lib/clicktest/client.sh"
for address in "local" "ssh://agent@vm-appqapoc-01" "ssh://a.b@host.example:2222" \
  "ssh://host" "ssh://user@" "ssh://user@host:" "Local" "SSH://u@h" "ssh://u@h:x" "foo"; do
  setup Darwin
  target="$address"
  run_doctor
  if validate_address "$address"; then expected="valid"; else expected="invalid"; fi
  if [[ "$out" == *"BAD  CLICKTEST_TARGET"* ]]; then actual="invalid"; else actual="valid"; fi
  assert_eq "$expected" "$actual" "the doctor agrees with validate_address on '$address'"
done

# --- clicktest.config ---

setup Darwin
sed -i.bak '/CLICKTEST_FILTER/d' "$root/clicktest.config"
run_doctor
assert_contains "$out" "MISS CLICKTEST_FILTER" "reports a variable missing from clicktest.config"
assert_contains "$(tail -1 <<<"$out")" "ssh: not ready" "an incomplete config makes ssh not ready"

setup Darwin
rm -f "$root/App.sln"
run_doctor
assert_contains "$out" "BAD  CLICKTEST_SOLUTION" "reports a solution that does not exist"

setup Darwin
rm -f "$root/tests/App.ClickTests/App.ClickTests.csproj"
run_doctor
assert_contains "$out" "BAD  CLICKTEST_PROJECT" "reports a Click test project that does not exist"

setup Darwin
mkdir -p "$root/src/App/bin/Release/net10.0-windows"
touch "$root/src/App/bin/Release/net10.0-windows/App.exe"
run_doctor
assert_contains "$out" "INFO CLICKTEST_APP_EXE built" "reports a built exe"
assert_contains "$out" "INFO CLICKTEST_APP_ARGS is not set" "a config without CLICKTEST_APP_ARGS is INFO only"
assert_not_contains "$out" "MISS CLICKTEST_APP_ARGS" "CLICKTEST_APP_ARGS is not required"

setup Darwin
echo 'CLICKTEST_APP_ARGS=--data copy:fixtures/app.db --title "x y"' >>"$root/clicktest.config"
run_doctor
assert_contains "$out" "INFO CLICKTEST_APP_ARGS is set" "reports that the explore start arguments are set"
assert_not_contains "$out" "copy:fixtures/app.db" "never prints the start arguments: they can hold a secret"

setup Darwin
rm -f "$root/clicktest.config"
run_doctor
assert_contains "$out" "MISS clicktest.config" "reports a missing clicktest.config"

setup Darwin
rm -f "$root/App.sln"
extra_env=(CLICKTEST_SOLUTION=Other.sln)
touch "$root/Other.sln"
run_doctor
assert_contains "$out" "OK   CLICKTEST_SOLUTION Other.sln (from the environment)" "an environment variable wins over the file"

setup Darwin
rm -rf "${root:?}/clicktest" "${root:?}/lib"
run_doctor
assert_contains "$out" "MISS run-command" "reports a repo without the Run command"
assert_contains "$out" "tools/install.sh" "names the installer as the fix"

# --- Windows: the Desktop session ---

setup MINGW64_NT-10.0-26100
extra_env=(SSH_CONNECTION="x")
run_doctor
assert_contains "$out" "INFO desktop" "reports what it knows about the Desktop session"
assert_contains "$out" "over SSH" "says the shell came in over SSH"
assert_contains "$out" "scheduled task" "says --target local reaches the desktop through a scheduled task"
assert_contains "$out" "ssh://agent@localhost" "names ssh://agent@localhost as the alternative"
assert_not_contains "$out" "cannot open a window" "does not say an SSH shell cannot open a window"
assert_contains "$(tail -1 <<<"$out")" "local: ready" "an SSH shell on Windows is not by itself a reason local is not ready"

setup MINGW64_NT-10.0-26100
extra_env=(SESSIONNAME=Console)
run_doctor
assert_contains "$out" "INFO desktop" "reports the console session"
assert_contains "$out" "cannot tell" "says what it cannot know (a locked screen)"
assert_contains "$(tail -1 <<<"$out")" "local: ready" "everything in place on Windows: local is ready"

# --- --require ---

setup MINGW64_NT-10.0-26100
extra_env=(SESSIONNAME=Console)
run_doctor --require local
assert_eq "0" "$status" "--require local exits 0 when local is ready"

setup MINGW64_NT-10.0-26100
fake dotnet "printf '8.0.404 [C:/Program Files/dotnet/sdk]\n'"
run_doctor --require local
assert_eq "1" "$status" "--require local exits 1 without the .NET 10 SDK"

setup Darwin
run_doctor --require local
assert_eq "1" "$status" "--require local exits 1 on a Mac"

setup Darwin
run_doctor --require ssh
assert_eq "0" "$status" "--require ssh exits 0 when ssh is ready"

setup Darwin
rm -f "$bin/az" "$bin/tailscale"
run_doctor --require ssh
assert_eq "0" "$status" "--require ssh does not need az or tailscale (a Target may already exist)"

setup Darwin
target=""
run_doctor --require ssh
assert_eq "1" "$status" "--require ssh exits 1 without CLICKTEST_TARGET"

setup Darwin
rm -f "$home/.ssh/id_ed25519.pub"
run_doctor --require ssh
assert_eq "1" "$status" "--require ssh exits 1 without an SSH key"

setup Darwin
run_doctor --require nonsense
assert_eq "2" "$status" "an unknown --require value exits 2"

setup Darwin
run_doctor --bogus
assert_eq "2" "$status" "an unknown option exits 2"

run_doctor --help
assert_eq "0" "$status" "--help exits 0"
assert_contains "$out" "Usage" "--help prints the usage"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
