#!/usr/bin/env bash
# Runs every unit test that needs no Target and no Azure access: the bash
# and PowerShell suites under tests/clicktest and tests/azure. Each file is
# its own process, so one failure does not stop the rest.
#   bash tests/run.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
failures=0

run_bash_test() {
  echo "== $1 =="
  if ! bash "$1"; then
    failures=$((failures + 1))
  fi
  echo
}

run_pwsh_test() {
  echo "== $1 =="
  if ! command -v pwsh >/dev/null 2>&1; then
    echo "SKIP: pwsh is not installed"
    echo
    return
  fi
  if ! pwsh -NoProfile -File "$1"; then
    failures=$((failures + 1))
  fi
  echo
}

while IFS= read -r -d '' file; do
  run_bash_test "$file"
done < <(find "$here" -name '*_test.sh' -print0 | sort -z)

while IFS= read -r -d '' file; do
  run_pwsh_test "$file"
done < <(find "$here" -name '*_test.ps1' -print0 | sort -z)

if [[ "$failures" -eq 0 ]]; then
  echo "All test files passed."
else
  echo "$failures test file(s) failed."
fi
exit "$failures"
