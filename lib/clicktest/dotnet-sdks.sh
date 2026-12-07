#!/usr/bin/env bash
# Names the .NET SDKs the projects in a repo need, one line each, newest
# first, such as 10.0.x: read from the TargetFramework(s) of every .csproj,
# skipping bin/ and obj/. click-test.yml gives the list to
# actions/setup-dotnet, so an app on another SDK than PrComment needs no
# edit of the workflow. .NET Framework (net48) and netstandard are skipped.
#   bash lib/clicktest/dotnet-sdks.sh [folder]   (default: the current one)
# Exit codes: 0 named at least one, 1 none found.
set -uo pipefail

root="${1:-.}"

sdks="$(find "$root" \( -name bin -o -name obj -o -name .git \) -prune -o -name '*.csproj' \
  -exec sed -n 's:.*<TargetFrameworks\{0,1\}>\([^<]*\)</TargetFrameworks\{0,1\}>.*:\1:p' {} + |
  tr ';' '\n' |
  sed -n 's/^[[:space:]]*net\([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1.\2.x/p' |
  sort -t. -k1,1nr -k2,2nr -u)"

if [[ -z "$sdks" ]]; then
  echo "No project under $root targets netX.Y."
  exit 1
fi
printf '%s\n' "$sdks"
