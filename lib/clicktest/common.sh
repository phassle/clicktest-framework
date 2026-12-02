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
