#!/usr/bin/env bash
# reject_open_ssh_source SOURCE
# Fails (and explains why, on stderr) when SOURCE means the whole internet:
# "*", "0.0.0.0/0", "Internet" or "Any" (any case, with surrounding
# whitespace). Spec acceptance criterion: "The create script rejects an SSH
# source that means the whole internet." Any specific address or CIDR range
# passes through unexamined; this only catches the "everyone" spellings.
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
