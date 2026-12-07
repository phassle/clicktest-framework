#!/usr/bin/env bash
# Tests for lib/clicktest/dotnet-sdks.sh, which names the .NET SDKs a repo's
# projects need, for actions/setup-dotnet in click-test.yml. Run with:
#   bash tests/clicktest/dotnet_sdks_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$(cd "$here/../.." && pwd)/lib/clicktest/dotnet-sdks.sh"

failures=0
tests_run=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

assert_eq() {
  tests_run=$((tests_run + 1))
  if [[ "$1" == "$2" ]]; then echo "PASS: $3"; else
    echo "FAIL: $3"
    echo "  expected: $1"
    echo "  actual:   $2"
    failures=$((failures + 1))
  fi
}

# project PATH FRAMEWORK-ELEMENT: a project file holding that element.
project() {
  mkdir -p "$(dirname "$repo/$1")"
  printf '<Project Sdk="Microsoft.NET.Sdk">\n  <PropertyGroup>\n    %s\n  </PropertyGroup>\n</Project>\n' "$2" >"$repo/$1"
}

run() {
  out="$(bash "$script" "$@" 2>&1)"
  status=$?
}

repo="$work/one"
project src/App/App.csproj '<TargetFramework>net8.0-windows</TargetFramework>'
project src/PrComment/PrComment.csproj '<TargetFramework>net10.0</TargetFramework>'
project src/PrComment.Core/PrComment.Core.csproj '<TargetFramework>net10.0</TargetFramework>'
run "$repo"
assert_eq "0" "$status" "exits 0 when a project names a framework"
assert_eq "$(printf '10.0.x\n8.0.x')" "$out" "one line per SDK, newest first, each once"

(cd "$repo" && bash "$script") >"$work/out" 2>&1
assert_eq "$out" "$(cat "$work/out")" "reads the current folder when no folder is given"

repo="$work/many"
project "src/My Lib/Lib.csproj" '<TargetFrameworks>net9.0;net48;netstandard2.0</TargetFrameworks>'
project src/App/App.csproj '<TargetFramework>net10.0-windows10.0.19041.0</TargetFramework>'
project src/App/bin/Release/Copy.csproj '<TargetFramework>net7.0</TargetFramework>'
project src/App/obj/Copy.csproj '<TargetFramework>net6.0</TargetFramework>'
run "$repo"
assert_eq "$(printf '10.0.x\n9.0.x')" "$out" "reads TargetFrameworks, skips .NET Framework, netstandard, bin and obj"

repo="$work/none"
project src/Old/Old.csproj '<TargetFramework>net48</TargetFramework>'
run "$repo"
assert_eq "1" "$status" "exits 1 when no project names a .NET framework"
assert_eq "No project under $repo targets netX.Y." "$out" "says why"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
