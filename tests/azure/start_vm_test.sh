#!/usr/bin/env bash
# Unit tests for infra/azure/start-vm.sh, with stub az and ssh commands so
# no Azure access is needed. Run with:
#   bash tests/azure/start_vm_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
script="$repo_root/infra/azure/start-vm.sh"

failures=0
tests_run=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Stub az: answers from files in $STUB_DIR and logs each call to az.log.
#   logged-in        exists  -> `az account show` succeeds
#   states           lines   -> each `get-instance-view` call pops the next line
#   start-fails      exists  -> `az vm start` fails
cat >"$work/az" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB_DIR/az.log"
case "$1 $2" in
  "account show") [[ -f "$STUB_DIR/logged-in" ]] ;;
  "vm get-instance-view")
    head -n1 "$STUB_DIR/states"
    if [[ "$(wc -l <"$STUB_DIR/states")" -gt 1 ]]; then
      tail -n +2 "$STUB_DIR/states" >"$STUB_DIR/states.tmp" && mv "$STUB_DIR/states.tmp" "$STUB_DIR/states"
    fi ;;
  "vm start") [[ ! -f "$STUB_DIR/start-fails" ]] ;;
  *) exit 0 ;;
esac
EOF
# Stub ssh: fails $STUB_DIR/ssh-failures times, then succeeds.
cat >"$work/ssh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB_DIR/ssh.log"
n="$(cat "$STUB_DIR/ssh-failures" 2>/dev/null || echo 0)"
if [[ "$n" -gt 0 ]]; then echo $((n - 1)) >"$STUB_DIR/ssh-failures"; exit 255; fi
EOF
chmod +x "$work/az" "$work/ssh"

cat >"$work/servers.txt" <<'EOF2'
# name  resource-group  ssh-user  [ssh-host]
vm-appqapoc-01   rg-appqapoc  agent

vm-other-02      rg-other     admin  other.example
EOF2

# Runs the script (with the given arguments, default vm-appqapoc-01) after
# calling the setup function $setup in a fresh stub dir; sets $out and $code.
run() {
  export STUB_DIR="$work/case$tests_run"
  mkdir -p "$STUB_DIR"
  "$1"; shift
  [[ $# -eq 0 ]] && set -- vm-appqapoc-01
  out="$(AZ="$work/az" SSH="$work/ssh" SLEEP=: SERVERS_FILE="$work/servers.txt" \
    "$script" "$@" 2>&1)"
  code=$?
}

check() {
  tests_run=$((tests_run + 1))
  if eval "$2"; then
    echo "PASS: $1"
  else
    echo "FAIL: $1 (exit $code)"
    echo "$out" | sed 's/^/    /'
    failures=$((failures + 1))
  fi
}

setup_not_logged_in() { echo "VM deallocated" >"$STUB_DIR/states"; }
run setup_not_logged_in
check "exits 2 and says to run az login when not logged in" \
  '[[ $code -eq 2 && "$out" == *"az login"* ]]'

setup_running() { touch "$STUB_DIR/logged-in"; echo "VM running" >"$STUB_DIR/states"; }
run setup_running
check "does not start a machine that is already running" \
  '[[ $code -eq 0 ]] && ! grep -q "^vm start" "$STUB_DIR/az.log"'
check "prints the SSH address when ready" \
  '[[ "$out" == *"ssh://agent@vm-appqapoc-01"* ]]'

setup_deallocated() {
  touch "$STUB_DIR/logged-in"
  printf 'VM deallocated\nVM running\n' >"$STUB_DIR/states"
  echo 2 >"$STUB_DIR/ssh-failures"
}
run setup_deallocated
check "starts a deallocated machine" \
  'grep -q "^vm start" "$STUB_DIR/az.log"'
check "waits until SSH answers, then exits 0" \
  '[[ $code -eq 0 && "$(wc -l <"$STUB_DIR/ssh.log")" -eq 3 ]]'

setup_deallocating() {
  touch "$STUB_DIR/logged-in"
  printf 'VM deallocating\nVM deallocating\nVM deallocated\nVM running\n' >"$STUB_DIR/states"
}
run setup_deallocating
check "waits for a machine that is still deallocating before starting it" \
  '[[ $code -eq 0 ]] && grep -q "^vm start" "$STUB_DIR/az.log"'

setup_start_fails() {
  touch "$STUB_DIR/logged-in"
  echo "VM deallocated" >"$STUB_DIR/states"
  touch "$STUB_DIR/start-fails"
}
run setup_start_fails
check "exits 1 when az vm start fails" '[[ $code -eq 1 ]]'

setup_ssh_never() {
  touch "$STUB_DIR/logged-in"
  echo "VM running" >"$STUB_DIR/states"
  echo 999 >"$STUB_DIR/ssh-failures"
}
run setup_ssh_never
check "exits 1 and names Tailscale when SSH never answers" \
  '[[ $code -eq 1 && "$out" == *"Tailscale"* ]]'

setup_two_listed() {
  touch "$STUB_DIR/logged-in"
  printf 'VM deallocated\nVM running\n' >"$STUB_DIR/states"
}
run setup_two_listed --list
check "--list shows every server with its state and address" \
  '[[ $code -eq 0 && "$out" == *"vm-appqapoc-01"*"VM deallocated"*"ssh://agent@vm-appqapoc-01"* \
     && "$out" == *"vm-other-02"*"VM running"*"ssh://admin@other.example"* ]]'
check "--list starts nothing" '! grep -q "^vm start" "$STUB_DIR/az.log"'

run setup_two_listed ""
check "with no server named, lists the servers, starts nothing and exits 2" \
  '[[ $code -eq 2 && "$out" == *"vm-other-02"* ]] && ! grep -q "^vm start" "$STUB_DIR/az.log"'

run setup_running nope-01
check "an unknown server exits 2 and names the known ones" \
  '[[ $code -eq 2 && "$out" == *"nope-01"* && "$out" == *"vm-appqapoc-01"* ]]'

run setup_deallocated vm-other-02
check "uses the resource group and SSH address from the server's line" \
  '[[ $code -eq 0 ]] && grep -q "^vm start.*-g rg-other -n vm-other-02" "$STUB_DIR/az.log" \
     && grep -q "admin@other.example" "$STUB_DIR/ssh.log"'

echo
echo "$tests_run tests, $failures failed"
[[ "$failures" -eq 0 ]]
