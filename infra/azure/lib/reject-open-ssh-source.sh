#!/usr/bin/env bash
# reject_open_ssh_source SOURCE
# Fails, with a message on stderr, when SOURCE means the whole internet: "*",
# "0.0.0.0/0", "Internet" or "Any" (any case, any whitespace). The Target is
# an auto-logon administrator machine, so its SSH port must not be open to
# everyone. A specific address or range passes unexamined.
reject_open_ssh_source() {
  local source="$1"
  local normalized
  normalized="$(printf '%s' "$source" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  case "$normalized" in
    '*' | '0.0.0.0/0' | 'internet' | 'any')
      echo "ALLOWED_SSH_SOURCE must not be the whole internet (got '$source')." \
        "Give a specific address or a narrow range instead, for example the office IP." >&2
      return 1
      ;;
  esac
  return 0
}
