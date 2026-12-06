#!/usr/bin/env bash
# The `clicktest restore` subcommand (Spec issue #40, "The Target"; decided
# in ticket #26; built in ticket #44, "Restore command, and leaving Remote
# Desktop safely"). Moves a Desktop session to the console, re-runs the
# Readiness check, and reboots the Target only if the check still fails.
#
# Requires common.sh (resolve_target, validate_address, ssh_exec,
# ssh_exec_script) and check.sh (run_probe, parse_readiness_report) to
# already be sourced, and CLICKTEST_LIB_DIR to point at this directory. The
# functions below that touch ssh, tscon or shutdown are exercised against a
# real Target by hand (no dependency-free unit test can stand in for one);
# see tests/clicktest/restore_test.sh for cmd_restore's own decision logic,
# which fakes them out the same way tests/clicktest/check_test.sh fakes
# run_probe.
#
# `clicktest run` never calls anything in this file -- see
# tests/clicktest/run_cmd_test.sh ("run never restores by itself"), which
# pins that as Spec acceptance criterion #2.
#
# Ticket #50 adds the lock refusal: `clicktest restore` refuses while a live
# lock is held, naming the holder, unless FORCE is given (`--force`, parsed
# by clicktest's own CLI). Requires lock.sh (lock_read, parse_lock_record,
# lock_is_stale) to already be sourced. An agent never passes --force on its
# own -- the click-test skill (ticket #48, not this ticket) says so.

# move_session_to_console TARGET
# Runs lib/clicktest/restore_judge.ps1 (pure, parses `quser`-style text) plus
# restore_probe.ps1 (the part that actually calls `quser`/`tscon.exe` on the
# Target), via common.sh's ssh_exec_script. Best-effort: cmd_restore decides
# whether the Target is ready by re-probing afterwards, not by this
# function's own exit status, so a `tscon` call that errors (e.g. because the
# session was already on the console) does not itself fail the restore.
# NEEDS A TARGET TO VERIFY FOR REAL -- see docs/adr/0003-run-over-ssh.md.
move_session_to_console() {
  local target="$1"
  local script
  script="$(cat "$CLICKTEST_LIB_DIR/restore_judge.ps1" "$CLICKTEST_LIB_DIR/restore_probe.ps1")"
  ssh_exec_script "$target" "$script"
}

# reboot_target TARGET
# The restore command's fallback (Spec/ticket #26: "reboots the Target only
# if the check still fails"). `shutdown.exe` ships with every Windows
# version, so this needs no extra tooling on the Target. NEEDS A TARGET TO
# VERIFY FOR REAL.
reboot_target() {
  local target="$1"
  ssh_exec "$target" 'shutdown.exe /r /t 0 /f /c "clicktest restore: the Desktop session was still not ready after moving it to the console"'
}

# cmd_restore TARGET_FLAG [FORCE]
# Implements `clicktest restore`. FORCE ("true"/"false", default "false") is
# clicktest's own --force flag. Exit codes:
#   0  the Target is now ready (it was already ready, or moving the session
#      to the console fixed it)
#   3  the Target could not be reached, or is still not ready after a reboot
#      was issued (the reboot drops the SSH connection, so readiness cannot
#      be confirmed synchronously -- run 'clicktest check' again once the
#      Target is back)
#   5  the call itself is wrong: a malformed address, or --target local
#      (a local session has no Remote Desktop session to restore)
#   6  the Target is busy: a live lock is held and FORCE was not given
#      (ticket #50)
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
