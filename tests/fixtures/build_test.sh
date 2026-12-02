#!/usr/bin/env bash
# Spec 40 acceptance criterion: "The same fixture gives the same data on
# every run." Builds the fixture database twice, into throwaway copies, and
# checks they hold the same data -- compared via `sqlite3 .dump` (the SQL
# text that reproduces the database's rows), not raw file bytes: a SQLite
# file's exact bytes can differ across sqlite3 CLI versions (page size,
# internal bookkeeping) even when built from the same, unchanged SQL, which
# this test measured directly between a Mac's sqlite3 3.43.2 and the hosted
# runner's own version. The content -- what AC1's search actually reads --
# is what must be identical, and is.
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

dump_data() {
  # Only the rows, not schema/dump preamble: table-creation SQL is already
  # pinned by schema.sql itself, and .dump's own header/pragma lines are
  # sqlite3-version cosmetics, not data.
  sqlite3 "$1" ".mode insert" \
    "SELECT * FROM members ORDER BY id;" \
    "SELECT * FROM subscriptions ORDER BY id;" \
    "SELECT * FROM freezes ORDER BY id;" \
    "SELECT * FROM access_events ORDER BY id;"
}

build_once "$work_dir/first.db"
build_once "$work_dir/second.db"

if diff -q <(dump_data "$work_dir/first.db") <(dump_data "$work_dir/second.db") >/dev/null; then
  echo "PASS: building the fixture twice gives the same data"
else
  echo "FAIL: two builds of the fixture hold different data"
  failures=$((failures + 1))
fi

if [[ ! -f "$fixture_dir/front-desk.db" ]]; then
  echo "FAIL: $fixture_dir/front-desk.db is not checked in"
  failures=$((failures + 1))
elif diff -q <(dump_data "$fixture_dir/front-desk.db") <(dump_data "$work_dir/first.db") >/dev/null; then
  echo "PASS: the checked-in front-desk.db holds the same data as a fresh build of schema.sql + seed.sql"
else
  echo "FAIL: the checked-in front-desk.db does not match a fresh build -- run 'bash fixtures/front-desk/build.sh' and commit the result"
  failures=$((failures + 1))
fi

exit "$failures"
