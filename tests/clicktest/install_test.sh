#!/usr/bin/env bash
# Tests for tools/install.sh, which copies the Click test framework into
# another repo. Each case installs into a fresh temp folder holding a tiny
# app project. No network. Run with:
#   bash tests/clicktest/install_test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
installer="$repo_root/tools/install.sh"

failures=0
tests_run=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass() { echo "PASS: $1"; }
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

assert_eq() {
  tests_run=$((tests_run + 1))
  if [[ "$1" == "$2" ]]; then pass "$3"; else
    fail "$3"
    echo "  expected: $1"
    echo "  actual:   $2"
  fi
}

assert_contains() {
  tests_run=$((tests_run + 1))
  if [[ "$1" == *"$2"* ]]; then pass "$3"; else
    fail "$3"
    echo "  expected to contain: $2"
    printf '%s\n' "$1" | sed 's/^/    /'
  fi
}

assert_not_contains() {
  tests_run=$((tests_run + 1))
  if [[ "$1" != *"$2"* ]]; then pass "$3"; else
    fail "$3"
    echo "  expected not to contain: $2"
  fi
}

assert_file() {
  tests_run=$((tests_run + 1))
  if [[ -f "$1" ]]; then pass "$2"; else fail "$2 ($1 is missing)"; fi
}

# new_repo: an empty repo with one WinForms app project, in $repo.
new_repo() {
  repo="$work/repo-$RANDOM$RANDOM"
  mkdir -p "$repo/src/Notes"
  cat >"$repo/src/Notes/Notes.csproj" <<'EOF'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net8.0-windows</TargetFramework>
    <UseWindowsForms>true</UseWindowsForms>
  </PropertyGroup>
</Project>
EOF
  printf 'bin/\nobj/\n' >"$repo/.gitignore"
}

# install ARGS...: runs the installer; sets out and status.
install() {
  out="$(bash "$installer" "$@" 2>&1)"
  status=$?
}

# --- A fresh install ---

new_repo
install "$repo" --app-project src/Notes/Notes.csproj
assert_eq "0" "$status" "a fresh install exits 0"

for file in clicktest lib/clicktest/client.sh lib/clicktest/win/Run.ps1 \
  tests/Notes.ClickTests/Shared/ClickTestBase.cs tests/Notes.ClickTests/Shared/ClickTestWait.cs \
  tests/Notes.ClickTests/Shared/ClickTestEvidence.cs \
  tests/Notes.ClickTests/Notes.ClickTests.csproj tests/Notes.ClickTests/NotesClickTestBase.cs \
  tests/Notes.ClickTests/MainWindowPage.cs tests/Notes.ClickTests/NotesClickTests.cs \
  clicktest.config .github/workflows/click-test.yml .github/workflows/evidence-branch-cleanup.yml \
  src/PrComment/PrComment.csproj src/PrComment.Core/PrComment.Core.csproj \
  .agents/skills/click-test/SKILL.md .agents/skills/setup-clicktest/SKILL.md \
  .agents/skills/setup-clicktest/scripts/doctor.sh AGENTS.md .clicktest-installed; do
  assert_file "$repo/$file" "installs $file"
done

tests_run=$((tests_run + 1))
if [[ -x "$repo/clicktest" ]]; then pass "clicktest is executable"; else fail "clicktest is executable"; fi

assert_contains "$out" "wrote    clicktest" "prints each file it wrote"
assert_contains "$out" "Now fill in" "prints what the person must fill in"
assert_contains "$out" "MainWindowPage.cs" "the fill-in list names the page object"
assert_contains "$out" "gherkin" "the fill-in list names the Spec's gherkin block"

config="$(cat "$repo/clicktest.config")"
assert_contains "$config" "CLICKTEST_SOLUTION=tests/Notes.ClickTests/Notes.ClickTests.csproj" "the config builds the Click test project"
assert_contains "$config" "CLICKTEST_PROJECT=tests/Notes.ClickTests/Notes.ClickTests.csproj" "the config names the Click test project"
assert_contains "$config" "CLICKTEST_FILTER=FullyQualifiedName~Notes.ClickTests" "the config filters on the Click test namespace"
assert_contains "$config" "CLICKTEST_APP_EXE=src/Notes/bin/Release/net8.0-windows/Notes.exe" "the config names the built exe"

csproj="$(cat "$repo/tests/Notes.ClickTests/Notes.ClickTests.csproj")"
assert_contains "$csproj" 'Include="..\..\src\Notes\Notes.csproj"' "the test project references the app project"
assert_contains "$csproj" "<TargetFramework>net8.0-windows</TargetFramework>" "the test project targets the app's framework"
assert_contains "$(cat "$repo/tests/Notes.ClickTests/NotesClickTestBase.cs")" '"Notes.exe"' "the subclass names the app's exe"

assert_eq "$(cat "$repo/tests/Notes.ClickTests/Shared/ClickTestBase.cs")" \
  "$(cat "$repo_root/tests/FrontDesk.ClickTests/Shared/ClickTestBase.cs")" "Shared/ is copied unchanged"
assert_eq "$(cat "$repo/.github/workflows/click-test.yml")" \
  "$(cat "$repo_root/.github/workflows/click-test.yml")" "the workflow is this repo's own, unchanged"

ignore="$(cat "$repo/.gitignore")"
for entry in "bin/" "evidence/" ".clicktest-explore/" "/explore-screenshot.png" "/explore-tree.txt"; do
  assert_contains "$ignore" "$entry" ".gitignore holds $entry"
done

for skill in click-test setup-clicktest; do
  tests_run=$((tests_run + 1))
  if [[ -L "$repo/.claude/skills/$skill" && -f "$repo/.claude/skills/$skill/SKILL.md" ]]; then
    pass ".claude/skills/$skill is a link that resolves"
  else
    fail ".claude/skills/$skill is a link that resolves"
  fi
done

assert_contains "$(cat "$repo/.clicktest-installed")" "source-commit " "the record names the source commit"
assert_contains "$(cat "$repo/AGENTS.md")" "Each Scenario is verified by exactly one Click test" "AGENTS.md holds the standing rule"

tests_run=$((tests_run + 1))
found="$(grep -rliE 'front.?desk' "$repo" || true)"
if [[ -z "$found" ]]; then pass "no installed file names the example app"; else
  fail "no installed file names the example app"
  printf '%s\n' "$found" | sed 's/^/    /'
fi

tests_run=$((tests_run + 1))
if [[ ! -e "$repo/src/PrComment/bin" && ! -e "$repo/src/PrComment/obj" ]]; then pass "no build output is copied"; else fail "no build output is copied"; fi

# --- Run twice: an update leaves the person's files alone ---

echo "CLICKTEST_APP_ARGS=--notes copy:fixtures/notes.txt" >>"$repo/clicktest.config"
echo "// my page object" >>"$repo/tests/Notes.ClickTests/MainWindowPage.cs"
echo "# my change" >>"$repo/.github/workflows/click-test.yml"
# An older framework file the person never edited: the record holds the
# hash of what is there now.
printf '# old engine\n' >"$repo/lib/clicktest/win/Run.ps1"
hash="$(git hash-object "$repo/lib/clicktest/win/Run.ps1")"
sed -i.bak "s#^framework [0-9a-f]* lib/clicktest/win/Run.ps1\$#framework $hash lib/clicktest/win/Run.ps1#" "$repo/.clicktest-installed"
rm -f "$repo/.clicktest-installed.bak"
config_before="$(cat "$repo/clicktest.config")"
gitignore_before="$(cat "$repo/.gitignore")"

install "$repo"
assert_eq "0" "$status" "a second run exits 0"
assert_contains "$out" "updated  lib/clicktest/win/Run.ps1" "an unedited framework file is updated"
assert_eq "$(cat "$repo_root/lib/clicktest/win/Run.ps1")" "$(cat "$repo/lib/clicktest/win/Run.ps1")" "the updated framework file is the new one"
assert_eq "$config_before" "$(cat "$repo/clicktest.config")" "a second run leaves clicktest.config alone"
assert_contains "$(cat "$repo/tests/Notes.ClickTests/MainWindowPage.cs")" "// my page object" "a second run leaves the page object alone"
assert_contains "$(cat "$repo/.github/workflows/click-test.yml")" "# my change" "a second run leaves an edited workflow alone"
assert_contains "$out" "kept     .github/workflows/click-test.yml" "says it kept the edited workflow"
assert_eq "$gitignore_before" "$(cat "$repo/.gitignore")" "a second run adds no .gitignore line twice"
assert_not_contains "$out" "Now fill in" "an update with nothing new to fill in asks for nothing"
assert_contains "$out" "of your own files left as they are" "says it left the person's files alone"

install "$repo" --force
assert_eq "0" "$status" "--force on an update exits 0"
assert_not_contains "$(cat "$repo/.github/workflows/click-test.yml")" "# my change" "--force replaces an edited framework file"
assert_eq "$config_before" "$(cat "$repo/clicktest.config")" "--force on an update still leaves clicktest.config alone"

# --- Refuses to overwrite a file it did not install ---

new_repo
printf '#!/usr/bin/env bash\necho mine\n' >"$repo/clicktest"
echo "CLICKTEST_SOLUTION=Mine.sln" >"$repo/clicktest.config"
install "$repo" --app-project src/Notes/Notes.csproj
assert_eq "1" "$status" "refuses when a file it would write is already there"
assert_contains "$out" "clicktest.config" "names each file it refuses to overwrite"
assert_contains "$out" "--force" "names --force"
assert_contains "$(cat "$repo/clicktest")" "echo mine" "leaves the existing file alone"
tests_run=$((tests_run + 1))
if [[ ! -e "$repo/lib/clicktest" && ! -e "$repo/.clicktest-installed" ]]; then pass "writes nothing at all when it refuses"; else fail "writes nothing at all when it refuses"; fi

install "$repo" --app-project src/Notes/Notes.csproj --force
assert_eq "0" "$status" "--force overwrites"
assert_contains "$(cat "$repo/clicktest.config")" "CLICKTEST_PROJECT=tests/Notes.ClickTests" "--force writes the template over the existing file"

# --- Wrong calls ---

install
assert_eq "2" "$status" "no repo exits 2"
install "$work/no-such-folder" --app-project x.csproj
assert_eq "2" "$status" "a repo that does not exist exits 2"
new_repo
install "$repo"
assert_eq "2" "$status" "a first install without --app-project exits 2"
install "$repo" --app-project src/Nothing/Nothing.csproj
assert_eq "2" "$status" "an app project that does not exist exits 2"
install "$repo" --app-project src/Notes/Notes.csproj --app-name 'Not valid'
assert_eq "2" "$status" "an app name that is not an identifier exits 2"
install "$repo_root" --app-project src/FrontDesk/FrontDesk.csproj
assert_eq "2" "$status" "refuses to install into its own repo"
install --help
assert_eq "0" "$status" "--help exits 0"
assert_contains "$out" "Usage" "--help prints the usage"

# --- --app-name, AssemblyName and another framework ---

new_repo
sed -i.bak 's#<UseWindowsForms>#<AssemblyName>NotesApp</AssemblyName><UseWindowsForms>#; s#net8.0-windows#net9.0-windows#' "$repo/src/Notes/Notes.csproj"
install "$repo" --app-project src/Notes/Notes.csproj --app-name Jot
assert_eq "0" "$status" "installs with --app-name"
assert_file "$repo/tests/Jot.ClickTests/Jot.ClickTests.csproj" "--app-name names the Click test project"
assert_contains "$(cat "$repo/clicktest.config")" "src/Notes/bin/Release/net9.0-windows/NotesApp.exe" "reads AssemblyName and TargetFramework from the app project"
assert_not_contains "$out" "dotnet-version" "an app on another SDK needs no edit of the workflow"
assert_eq "$(printf '10.0.x\n9.0.x')" "$(cd "$repo" && bash lib/clicktest/dotnet-sdks.sh)" \
  "the installed repo names both SDKs: PrComment's and the app's"
assert_contains "$(cat "$repo/.github/workflows/click-test.yml")" "lib/clicktest/dotnet-sdks.sh" \
  "the workflow reads the SDKs from the repo"

# --- An app whose TargetFramework is not netX.Y-windows ---

new_repo
sed -i.bak 's#<TargetFramework>net8.0-windows</TargetFramework>##' "$repo/src/Notes/Notes.csproj"
install "$repo" --app-project src/Notes/Notes.csproj
assert_eq "0" "$status" "installs for an app with no TargetFramework of its own"
assert_contains "$(cat "$repo/tests/Notes.ClickTests/Notes.ClickTests.csproj")" \
  "<TargetFramework>net10.0-windows</TargetFramework>" "the fallback framework is net10.0-windows"
assert_contains "$out" "targets net10.0-windows" "says which framework the Click test project took"

# --- AGENTS.md of the person's own ---

new_repo
printf '# AGENTS.md\n\nOur own rules.\n' >"$repo/AGENTS.md"
install "$repo" --app-project src/Notes/Notes.csproj
assert_eq "0" "$status" "an AGENTS.md of the person's own is not a conflict"
assert_eq "$(printf '# AGENTS.md\n\nOur own rules.')" "$(cat "$repo/AGENTS.md")" "leaves the person's AGENTS.md alone"
assert_contains "$out" "AGENTS.md" "asks the person to add the standing rule"

echo
echo "$tests_run tests, $failures failures"
[[ "$failures" -eq 0 ]]
