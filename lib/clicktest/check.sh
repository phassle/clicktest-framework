#!/usr/bin/env bash
# The `clicktest check` subcommand: the Readiness check (read-only). Requires
# common.sh (validate_address, resolve_target) to already be sourced, and
# CLICKTEST_LIB_DIR to point at this directory.

# parse_readiness_report TEXT
# Parses the READY=/RESOLUTION=/REASON= lines that Format-ReadinessReport
# (lib/clicktest/judge.ps1) prints, into the globals READINESS_READY
# ("true"/"false"), READINESS_RESOLUTION and the array READINESS_REASONS.
# Fails when no READY= line is found, e.g. the probe crashed before judging.
parse_readiness_report() {
  local text="$1"
  READINESS_READY=""
  READINESS_RESOLUTION=""
  READINESS_REASONS=()
  local line
  while IFS= read -r line; do
    case "$line" in
      READY=*) READINESS_READY="${line#READY=}" ;;
      RESOLUTION=*) READINESS_RESOLUTION="${line#RESOLUTION=}" ;;
      REASON=*) READINESS_REASONS+=("${line#REASON=}") ;;
    esac
  done <<< "$text"
  [[ -n "$READINESS_READY" ]]
}

# run_probe TARGET
# Runs the Readiness probe (lib/clicktest/judge.ps1 + lib/clicktest/probe.ps1)
# against TARGET ("local" or "ssh://user@host[:port]") and prints its report
# on success. This is the only function here that touches another process or
# the network; cmd_check's tests override it, so everything else in this file
# is tested without ssh or pwsh (see tests/clicktest/check_test.sh). Needs a
# real Target to verify for real.
run_probe() {
  local target="$1"
  local probe_script
  probe_script="$(cat "$CLICKTEST_LIB_DIR/judge.ps1" "$CLICKTEST_LIB_DIR/probe.ps1")"

  if [[ "$target" == "local" ]]; then
    pwsh -NoProfile -NonInteractive -Command - <<< "$probe_script"
    return $?
  fi

  local address="${target#ssh://}"
  local hostport="${address#*@}"
  local user="${address%%@*}"
  local host="${hostport%%:*}"
  local port="22"
  [[ "$hostport" == *:* ]] && port="${hostport##*:}"

  ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$port" "$user@$host" \
    pwsh -NoProfile -NonInteractive -Command - <<< "$probe_script"
}

# cmd_check TARGET_FLAG
# Implements `clicktest check`: resolves the Target, runs the Readiness
# probe, and reports the verdict. Exit codes, per the Spec:
#   0  the Target is ready
#   3  the Target is not ready, or could not be reached
#   5  the call itself is wrong (bad address; resolve_target handles the
#      "no Target given" case and exits 5 itself)
cmd_check() {
  local target
  target="$(resolve_target "$1")" || exit $?

  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi

  local report
  if ! report="$(run_probe "$target")"; then
    echo "Could not reach the Target at '$target'." >&2
    exit 3
  fi

  if ! parse_readiness_report "$report"; then
    echo "The Target at '$target' returned no readiness report. Raw output:" >&2
    echo "$report" >&2
    exit 3
  fi

  echo "Resolution: $READINESS_RESOLUTION"

  if [[ "$READINESS_READY" == "true" ]]; then
    echo "Target is ready."
    exit 0
  fi

  echo "Target is not ready:" >&2
  local reason
  for reason in "${READINESS_REASONS[@]}"; do
    echo "  - $reason" >&2
  done
  exit 3
}
