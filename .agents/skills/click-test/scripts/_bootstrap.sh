#!/usr/bin/env bash
# Sourced by every explore-*.sh in this folder. Finds the repo root from
# this file's own location, so the scripts work from any directory, and
# loads the Run command's helpers and explore.sh.
set -uo pipefail

_explore_scripts_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_explore_repo_root="$(cd "$_explore_scripts_dir/../../../.." && pwd)"
export CLICKTEST_LIB_DIR="$_explore_repo_root/lib/clicktest"
export CLICKTEST_REPO_ROOT="$_explore_repo_root"

# shellcheck source=../../../../lib/clicktest/common.sh
source "$CLICKTEST_LIB_DIR/common.sh"
# shellcheck source=../../../../lib/clicktest/run.sh
source "$CLICKTEST_LIB_DIR/run.sh"
# shellcheck source=../../../../lib/clicktest/explore.sh
source "$CLICKTEST_LIB_DIR/explore.sh"
