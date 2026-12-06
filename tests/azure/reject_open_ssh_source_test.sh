#!/usr/bin/env bash
# Unit tests for infra/azure/lib/reject-open-ssh-source.sh: create-vm.sh must
# refuse an SSH source that means the whole internet (Spec acceptance
# criterion; AC30). Run with:
#   bash tests/azure/reject_open_ssh_source_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
# shellcheck source=../../infra/azure/lib/reject-open-ssh-source.sh
source "$repo_root/infra/azure/lib/reject-open-ssh-source.sh"

failures=0
tests_run=0

for open in '*' '0.0.0.0/0' 'Internet' 'INTERNET' 'internet' 'Any' 'ANY' 'any' '  Any  '; do
  tests_run=$((tests_run + 1))
  if reject_open_ssh_source "$open" >/dev/null 2>&1; then
    echo "FAIL: reject_open_ssh_source should reject '$open'"
    failures=$((failures + 1))
  else
    echo "PASS: reject_open_ssh_source rejects '$open'"
  fi
done

tests_run=$((tests_run + 1))
message="$(reject_open_ssh_source '*' 2>&1 >/dev/null || true)"
if [[ "$message" == *"whole internet"* ]]; then
  echo "PASS: the rejection message explains why"
else
  echo "FAIL: the rejection message should explain why (got: $message)"
  failures=$((failures + 1))
fi

for ok in '203.0.113.7' '203.0.113.0/24' '100.64.0.0/10' '198.51.100.5/32'; do
  tests_run=$((tests_run + 1))
  if reject_open_ssh_source "$ok" >/dev/null 2>&1; then
    echo "PASS: reject_open_ssh_source accepts a specific address or range: '$ok'"
  else
    echo "FAIL: reject_open_ssh_source should accept a specific address or range: '$ok'"
    failures=$((failures + 1))
  fi
done

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
