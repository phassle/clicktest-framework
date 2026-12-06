#!/usr/bin/env bash
# Builds fixtures/front-desk/front-desk.db from schema.sql and seed.sql.
# Deterministic: both .sql files are a fixed list of statements, so running
# this twice produces byte-identical output (Spec 40 acceptance criterion,
# "The same fixture gives the same data on every run"). The front desk app
# and its Click tests read the checked-in front-desk.db directly; this
# script is only how a maintainer regenerates it after editing schema.sql or
# seed.sql -- see NOTE.md beside this file for why it exists instead of
# beefcake's own seed command.
#   bash fixtures/front-desk/build.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
db_path="$here/front-desk.db"

rm -f "$db_path"
sqlite3 "$db_path" < "$here/schema.sql"
sqlite3 "$db_path" < "$here/seed.sql"

echo "Built $db_path"
