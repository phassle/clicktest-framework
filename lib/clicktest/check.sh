#!/usr/bin/env bash
# `clicktest check`: the Readiness check. Read-only. Needs common.sh sourced
# and CLICKTEST_LIB_DIR set.

# parse_readiness_report TEXT
# Reads the READY=, RESOLUTION= and REASON= lines that judge.ps1 prints into
# READINESS_READY ("true"/"false"), READINESS_RESOLUTION and the array
# READINESS_REASONS. Fails when there is no READY= line.
parse_readiness_report() {
  local text="$1"
  READINESS_READY=""
  READINESS_RESOLUTION=""
  READINESS_REASONS=()
  local line
  while IFS= read -r line; do
    line="${line%$'\r'}" # a Windows Target ends its lines with CRLF
    case "$line" in
      READY=*) READINESS_READY="${line#READY=}" ;;
      RESOLUTION=*) READINESS_RESOLUTION="${line#RESOLUTION=}" ;;
      REASON=*) READINESS_REASONS+=("${line#REASON=}") ;;
    esac
  done <<< "$text"
  [[ -n "$READINESS_READY" ]]
}

# run_probe TARGET
# Sends judge.ps1 followed by probe.ps1 to TARGET as one script and prints the
# report. Tests replace this function.
run_probe() {
  local target="$1"
  local probe_script
  probe_script="$(cat "$CLICKTEST_LIB_DIR/judge.ps1" "$CLICKTEST_LIB_DIR/probe.ps1")"
  ssh_exec_script "$target" "$probe_script"
}

# cmd_check TARGET_FLAG
# Exits 0 when the Target is ready, 3 when it is not ready or cannot be
# reached, 5 when the call is wrong.
cmd_check() {
  local target
  target="$(resolve_target "$1")" || exit $?

  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi

  # The probe exits non-zero both when the Target is not ready and when it
  # cannot be reached. Only a Target that was reached prints a report.
  local report probe_status=0
  report="$(run_probe "$target")" || probe_status=$?

  if ! parse_readiness_report "$report"; then
    if [[ -z "$report" ]]; then
      echo "Could not reach the Target at '$target'." >&2
    else
      echo "The Target at '$target' returned no readiness report (probe exit $probe_status). Raw output:" >&2
      echo "$report" >&2
    fi
    exit 3
  fi

  echo "Resolution: $READINESS_RESOLUTION"

  if [[ "$READINESS_READY" == "true" ]]; then
    echo "Target is ready."
    exit 0
  fi

  echo "Target is not ready:" >&2
  local reason
  for reason in ${READINESS_REASONS[@]+"${READINESS_REASONS[@]}"}; do
    echo "  - $reason" >&2
  done
  exit 3
}
