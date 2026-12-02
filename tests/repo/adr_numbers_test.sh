#!/usr/bin/env bash
# Fails when two ADRs in docs/adr share a number. Parallel agents each pick
# "the next number", so a clash shows up only after both branches merge.
#   bash tests/repo/adr_numbers_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
adr_dir="${ADR_DIR:-$here/../../docs/adr}"

duplicates="$(find "$adr_dir" -maxdepth 1 -name '[0-9][0-9][0-9][0-9]-*.md' -exec basename {} \; \
  | cut -c1-4 | sort | uniq -d)"

if [[ -n "$duplicates" ]]; then
  for number in $duplicates; do
    echo "FAIL: more than one ADR uses the number $number:"
    find "$adr_dir" -maxdepth 1 -name "$number-*.md" -exec basename {} \; | sed 's/^/  /'
  done
  echo "Renumber the newer ADR to the next free number and update links to it."
  exit 1
fi

echo "PASS: every ADR in docs/adr has its own number"
