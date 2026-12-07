#!/usr/bin/env bash
# Helpers the infra/azure scripts share. Source it.

# print_help SCRIPT
# Prints SCRIPT's leading comment block (after the #! line) without the "# ".
print_help() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$1"
}

# run_ps_file_on_target ADDRESS FILE
# Runs a PowerShell script file on the Target over SSH and exits with its
# exit code. It is sent as -EncodedCommand (UTF-16LE, base64): the Target's
# SSH shell is Windows PowerShell 5.1, where an inline command with nested
# quotes breaks, and `powershell -Command -` runs stdin line by line, which
# breaks multi-line blocks. PowerShell's progress records (CLIXML) are
# filtered out of stderr.
run_ps_file_on_target() {
  local encoded
  encoded="$(iconv -f UTF-8 -t UTF-16LE "$2" | base64 | tr -d '\n')"
  ssh -o BatchMode=yes -o ConnectTimeout=15 "${1#ssh://}" \
    "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded" \
    2> >(grep -v -e '^#< CLIXML' -e '^<Objs' >&2)
}
