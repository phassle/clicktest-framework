#!/usr/bin/env bash
# Starts an Azure server from servers.txt if it is stopped, and waits until it
# answers on SSH. Safe to run at any time: a running server is left alone.
#
#   infra/azure/start-vm.sh --list            # every server, its state, its address
#   infra/azure/start-vm.sh <name>            # start it and wait for SSH
#   infra/azure/start-vm.sh <name> --check    # then also run the Readiness check
#
# With no name it prints the list and exits 2 without starting anything.
# A new server is one more line in servers.txt (next to this script):
#   <name> <resource-group> <ssh-user> [<ssh-host>, default <name>]
#
# Settings (environment, all optional):
#   SUBSCRIPTION    Azure subscription; default: the az CLI's current one
#   SERVERS_FILE    default servers.txt next to this script
#   SSH_TRIES       default 40, 6 s apart (about 4 minutes)
#
# Exit codes: 0 the server is up and answers on SSH (with --list: the list was
# printed; with --check: the Readiness check passed too); 1 it could not be
# started or never answered; 2 no server or an unknown one was named, or a
# prerequisite is missing (az not installed or not logged in, bad flag).
set -uo pipefail

AZ="${AZ:-az}"
SSH="${SSH:-ssh}"
SLEEP="${SLEEP:-sleep}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/target.sh
source "$here/lib/target.sh"
SERVERS_FILE="${SERVERS_FILE:-$here/servers.txt}"
SSH_TRIES="${SSH_TRIES:-40}"

say() { echo "start-vm: $*"; }

run_check=0
list_only=0
name=""
for arg in "$@"; do
  case "$arg" in
    --check) run_check=1 ;;
    --list) list_only=1 ;;
    -h|--help) print_help "$0"; exit 0 ;;
    -*) say "unknown argument '$arg' (see --help)" >&2; exit 2 ;;
    "") ;;
    *)
      if [[ -n "$name" ]]; then say "name one server, not '$name' and '$arg'" >&2; exit 2; fi
      name="$arg" ;;
  esac
done

if [[ ! -r "$SERVERS_FILE" ]]; then
  say "cannot read the server list $SERVERS_FILE" >&2; exit 2
fi

# The server lines, without comments and blank lines.
servers() { sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$SERVERS_FILE"; }

if ! command -v "$AZ" >/dev/null 2>&1; then
  say "the Azure CLI (az) is not installed" >&2; exit 2
fi

sub_args=()
[[ -n "${SUBSCRIPTION:-}" ]] && sub_args=(--subscription "$SUBSCRIPTION")

if ! "$AZ" account show ${sub_args[@]+"${sub_args[@]}"} >/dev/null 2>&1; then
  say "not logged in to Azure: run 'az login' first, then run this again" >&2
  exit 2
fi

# power_state <resource-group> <name>
power_state() {
  "$AZ" vm get-instance-view ${sub_args[@]+"${sub_args[@]}"} -g "$1" -n "$2" \
    --query "instanceView.statuses[?starts_with(code,'PowerState/')].displayStatus | [0]" \
    -o tsv 2>/dev/null
}

print_list() {
  printf '%-24s %-18s %s\n' NAME STATE ADDRESS
  local n rg user host state
  while read -r n rg user host _; do
    state="$(power_state "$rg" "$n")"
    printf '%-24s %-18s %s\n' "$n" "${state:-not found}" "ssh://$user@${host:-$n}"
  done < <(servers)
}

if [[ "$list_only" -eq 1 ]]; then
  print_list
  exit 0
fi

if [[ -z "$name" ]]; then
  print_list
  say "name the server to start: start-vm.sh <name>" >&2
  exit 2
fi

line="$(servers | awk -v n="$name" '$1 == n { print; exit }')"
if [[ -z "$line" ]]; then
  say "'$name' is not in $SERVERS_FILE. Known servers:" >&2
  servers | awk '{ print "  " $1 }' >&2
  exit 2
fi
read -r _ resource_group ssh_user ssh_host _ <<<"$line"
ssh_host="${ssh_host:-$name}"
target="ssh://$ssh_user@$ssh_host"

state="$(power_state "$resource_group" "$name")"
if [[ -z "$state" ]]; then
  say "cannot find $name in $resource_group (wrong subscription? set SUBSCRIPTION)" >&2
  exit 1
fi
say "$name is: $state"

# A server on its way down must finish before it can be started again.
tries=0
while [[ "$state" == "VM deallocating" || "$state" == "VM stopping" ]]; do
  tries=$((tries + 1))
  if [[ "$tries" -gt 60 ]]; then say "still '$state' after 5 minutes" >&2; exit 1; fi
  "$SLEEP" 5
  state="$(power_state "$resource_group" "$name")"
done

if [[ "$state" != "VM running" ]]; then
  say "starting $name (takes a minute or two)"
  if ! "$AZ" vm start ${sub_args[@]+"${sub_args[@]}"} -g "$resource_group" -n "$name" >/dev/null; then
    say "az vm start failed" >&2; exit 1
  fi
fi

say "waiting for SSH at $target"
for ((i = 1; i <= SSH_TRIES; i++)); do
  if "$SSH" -o BatchMode=yes -o ConnectTimeout=5 "$ssh_user@$ssh_host" exit >/dev/null 2>&1; then
    say "ready: $target"
    if [[ "$run_check" -eq 1 ]]; then
      "$here/../../clicktest" check --target "$target" || exit 1
    fi
    exit 0
  fi
  "$SLEEP" 6
done

say "$name is running but $target does not answer on SSH." >&2
say "Check that Tailscale is connected on this computer ('tailscale status')." >&2
exit 1
