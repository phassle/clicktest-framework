#!/usr/bin/env bash
# Spec 40 acceptance criterion: "The same fixture gives the same data on
# every run." Builds the fixture database twice, into throwaway copies, and
# checks they are byte-identical.
#   bash tests/fixtures/build_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fixture_dir="$here/../../fixtures/front-desk"
failures=0

if ! command -v sqlite3 >/dev/null 2>&1; then
  echo "SKIP: sqlite3 is not installed"
  exit 0
fi

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

build_once() {
  local out_db="$1"
  sqlite3 "$out_db" < "$fixture_dir/schema.sql"
  sqlite3 "$out_db" < "$fixture_dir/seed.sql"
}

build_once "$work_dir/first.db"
build_once "$work_dir/second.db"

if cmp -s "$work_dir/first.db" "$work_dir/second.db"; then
  echo "PASS: building the fixture twice gives byte-identical databases"
else
  echo "FAIL: two builds of the fixture differ"
  failures=$((failures + 1))
fi

if [[ ! -f "$fixture_dir/front-desk.db" ]]; then
  echo "FAIL: $fixture_dir/front-desk.db is not checked in"
  failures=$((failures + 1))
elif cmp -s "$fixture_dir/front-desk.db" "$work_dir/first.db"; then
  echo "PASS: the checked-in front-desk.db matches a fresh build of schema.sql + seed.sql"
else
  echo "FAIL: the checked-in front-desk.db does not match a fresh build -- run 'bash fixtures/front-desk/build.sh' and commit the result"
  failures=$((failures + 1))
fi

exit "$failures"
