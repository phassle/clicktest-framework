#!/usr/bin/env bash
# Sourced by every explore-*.sh script in this folder. Resolves the repo
# root from this script's own location (so these scripts stay callable from
# the repo root, or anywhere else, the same way the top-level `clicktest`
# resolves its own CLICKTEST_LIB_DIR) and loads the Run command's shared
# helpers plus explore.sh (ticket #48).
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
