#!/usr/bin/env bash
# `clicktest restore`: moves the Desktop session to the console, re-runs the
# Readiness check, and reboots the Target only if it is still not ready.
# `clicktest run` never calls this. Needs common.sh, check.sh and lock.sh
# sourced, and CLICKTEST_LIB_DIR set.

# move_session_to_console TARGET
# Sends restore_judge.ps1 followed by restore_probe.ps1 to TARGET. They find
# the Active session with quser and move it to the console with tscon. The
# exit status does not matter: cmd_restore re-runs the Readiness check after.
move_session_to_console() {
  local target="$1"
  local script
  script="$(cat "$CLICKTEST_LIB_DIR/restore_judge.ps1" "$CLICKTEST_LIB_DIR/restore_probe.ps1")"
  ssh_exec_script "$target" "$script"
}

# reboot_target TARGET
# Reboots TARGET. This is the fallback that works in practice: tscon issued
# over SSH does not reconnect a disconnected session, and a reboot with
# auto-logon does. See docs/adr/0003-run-over-ssh.md.
reboot_target() {
  local target="$1"
  ssh_exec "$target" 'shutdown.exe /r /t 0 /f /c "clicktest restore: the Desktop session was still not ready after moving it to the console"'
}

# cmd_restore TARGET_FLAG [FORCE]
# FORCE is "true" or "false" (the --force flag). Exit codes:
#   0  the Target is ready, with or without the move
#   3  the Target could not be reached, or a reboot was issued. The reboot
#      drops the SSH connection, so run `clicktest check` again afterwards.
#   5  the call is wrong: a malformed address, or --target local
#   6  a live lock is held and FORCE is not "true"
cmd_restore() {
  local target_flag="$1" force="${2:-false}"
  local target
  target="$(resolve_target "$target_flag")" || exit $?

  if ! validate_address "$target"; then
    echo "Malformed Target address: '$target'. The address is exactly 'local' or 'ssh://user@host[:port]'." >&2
    exit 5
  fi

  if [[ "$target" == "local" ]]; then
    echo "clicktest restore is for an ssh:// Target: a local session has no Remote Desktop session to restore." >&2
    exit 5
  fi

  if [[ "$force" != "true" ]]; then
    local existing_lock
    existing_lock="$(lock_read "$target" 2>/dev/null)" || existing_lock=""
    if parse_lock_record "$existing_lock"; then
      local now_epoch
      now_epoch="$(date -u +%s)"
      if ! lock_is_stale "$LOCK_START_EPOCH" "$LOCK_TIMEOUT_SECONDS" "$now_epoch"; then
        echo "The Target at '$target' is busy: a live lock is held by $LOCK_CALLER (run $LOCK_RUN_ID) since $(format_epoch_utc "$LOCK_START_EPOCH"). 'clicktest restore' refuses while a run holds the Target; pass --force to override. An agent should never pass --force on its own." >&2
        exit 6
      fi
    fi
  fi

  local report probe_status=0
  report="$(run_probe "$target")" || probe_status=$?
  if ! parse_readiness_report "$report"; then
    echo "Could not reach the Target at '$target' (probe exit $probe_status)." >&2
    exit 3
  fi

  if [[ "$READINESS_READY" == "true" ]]; then
    echo "Target is already ready (resolution $READINESS_RESOLUTION). Nothing to restore."
    exit 0
  fi

  echo "Target is not ready:"
  local reason
  for reason in ${READINESS_REASONS[@]+"${READINESS_REASONS[@]}"}; do
    echo "  - $reason"
  done

  echo "Moving the Desktop session to the console..."
  move_session_to_console "$target" >/dev/null 2>&1 || true

  report="$(run_probe "$target")" || probe_status=$?
  if ! parse_readiness_report "$report"; then
    echo "Could not reach the Target at '$target' after moving the session to the console (probe exit $probe_status)." >&2
    exit 3
  fi

  if [[ "$READINESS_READY" == "true" ]]; then
    echo "Target is now ready (resolution $READINESS_RESOLUTION)."
    exit 0
  fi

  echo "Target is still not ready after moving the session to the console:"
  for reason in ${READINESS_REASONS[@]+"${READINESS_REASONS[@]}"}; do
    echo "  - $reason"
  done
  echo "Rebooting the Target..."
  reboot_target "$target" >/dev/null 2>&1 || true
  echo "Reboot issued. The Target will be unreachable for a short time; run 'clicktest check' again once it is back." >&2
  exit 3
}
