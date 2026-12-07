#!/usr/bin/env bash
# Copies the Click test framework from this repo into another repo, as
# tools/install-manifest.txt lists it, and fills in the app's names. Run it
# again to update: framework files the person has not edited are replaced;
# the person's own files are never touched without --force. What was
# installed, and from which commit, is recorded in .clicktest-installed.
#
# Runs on macOS, Linux and Git Bash on Windows (bash 3.2+). Needs git.
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: tools/install.sh <your-repo> [--app-project <path>] [--app-name <Name>] [--force]

Copies the Click test framework into <your-repo>: the Run command, the shared
Click test classes in a new tests/<Name>.ClickTests project, clicktest.config,
the Outer loop workflow, PrComment, the click-test and setup-clicktest skills
and .gitignore lines. Then prints what you must fill in.

  --app-project <path>  your app's .csproj, relative to <your-repo>. Needed on
                        the first install; remembered after that.
  --app-name <Name>     names the Click test project <Name>.ClickTests and its
                        namespace. Default: the .csproj's name.
  --force               overwrite files the installer did not write, and
                        framework files you edited. Your own files
                        (clicktest.config, the Click test project's own
                        classes) are overwritten too.

Run it again to update: framework files you have not edited are replaced,
your own files are left alone.

Exit codes: 0 done, 1 refused (a file is in the way; nothing was written),
2 a wrong call.
EOF
}

die() {
  echo "$1" >&2
  exit 2
}

source_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
manifest="$source_dir/tools/install-manifest.txt"
record_name=".clicktest-installed"
rule_marker="Each Scenario is verified by exactly one Click test"

repo="" app_project="" app_name="" force=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-project) [[ $# -ge 2 ]] || die "--app-project needs a path."; app_project="$2"; shift 2 ;;
    --app-name) [[ $# -ge 2 ]] || die "--app-name needs a name."; app_name="$2"; shift 2 ;;
    --force) force=true; shift ;;
    -h | --help) usage; exit 0 ;;
    -*) usage >&2; die "Unknown option: $1" ;;
    *) [[ -z "$repo" ]] || die "Only one repo, please: $1"; repo="$1"; shift ;;
  esac
done

[[ -n "$repo" ]] || { usage >&2; die "Name the repo to install into."; }
[[ -d "$repo" ]] || die "No such folder: $repo"
repo="$(cd "$repo" && pwd)"
[[ "$repo" != "$source_dir" ]] || die "That is this repo itself; name another repo."
command -v git >/dev/null 2>&1 || die "git is needed."

record="$repo/$record_name"

# record_value KEY: a key's value from the record, if there is one.
record_value() {
  [[ -f "$record" ]] || return 0
  sed -n "s/^$1 //p" "$record" | head -n1
}

# recorded_hash PATH: the hash a file had when it was installed.
recorded_hash() {
  [[ -f "$record" ]] || return 0
  awk -v p="$1" '($1 == "framework" || $1 == "template") && $3 == p { print $2; exit }' "$record"
}

[[ -n "$app_project" ]] || app_project="$(record_value app-project)"
[[ -n "$app_name" ]] || app_name="$(record_value app-name)"
[[ -n "$app_project" ]] || die "Name your app's project with --app-project <path to its .csproj>."
app_project="${app_project#./}"
[[ -f "$repo/$app_project" ]] || die "No such project in $repo: $app_project"
[[ "$app_project" == *.csproj ]] || die "--app-project names a .csproj: $app_project"

if [[ -z "$app_name" ]]; then
  app_name="$(basename "$app_project" .csproj | tr -cd 'A-Za-z0-9_')"
fi
[[ "$app_name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] ||
  die "--app-name must be a C# name (letters, digits, _): $app_name"

# csproj_property NAME: a property's value from the app's project file.
csproj_property() {
  sed -n "s:.*<$1>\([^<]*\)</$1>.*:\1:p" "$repo/$app_project" | head -n1
}

assembly="$(csproj_property AssemblyName)"
[[ -n "$assembly" ]] || assembly="$(basename "$app_project" .csproj)"
tfm="$(csproj_property TargetFramework)"
tfm_note=""
if [[ ! "$tfm" =~ ^net[0-9]+\.[0-9]+-windows ]]; then
  tfm_note="The app's TargetFramework is '${tfm:-not found}', not netX.Y-windows: the Click test project targets net8.0-windows; check that it can reference the app."
  tfm="net8.0-windows"
fi
app_dir="$(dirname "$app_project")"
app_exe_path="$app_dir/bin/Release/$tfm/$assembly.exe"
app_project_ref="..\\..\\$(printf '%s' "$app_project" | tr '/' '\\')"

source_commit="$(git -C "$source_dir" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git -C "$source_dir" status --porcelain -- clicktest lib tools tests/FrontDesk.ClickTests/Shared \
  src/PrComment src/PrComment.Core .github/workflows .agents/skills 2>/dev/null)" ]]; then
  source_commit="$source_commit+local-changes"
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

# render SOURCE OUT: a template with the app's names filled in.
render() {
  local ref_escaped="${app_project_ref//\\/\\\\}"
  sed -e "s|{{APP}}|$app_name|g" \
    -e "s|{{APP_EXE}}|$assembly.exe|g" \
    -e "s|{{APP_EXE_PATH}}|$app_exe_path|g" \
    -e "s|{{APP_PROJECT_REF}}|$ref_escaped|g" \
    -e "s|{{TFM}}|$tfm|g" "$1" >"$2"
}

# The plan, one line per file: kind<TAB>staged copy<TAB>destination.
plan="$stage/plan"
: >"$plan"
links="" ignores="" rules=""
n=0
while read -r kind src dest; do
  case "$kind" in
    "" | \#*) continue ;;
  esac
  dest="${dest//\{\{APP\}\}/$app_name}"
  case "$kind" in
    framework)
      if [[ "$src" == */ ]]; then
        while IFS= read -r file; do
          [[ -f "$source_dir/$file" ]] || continue
          n=$((n + 1))
          cp -p "$source_dir/$file" "$stage/$n"
          printf 'framework\t%s\t%s\n' "$stage/$n" "$dest${file#"$src"}" >>"$plan"
        done < <(git -C "$source_dir" ls-files --cached --others --exclude-standard -- "$src" | sort -u)
      else
        n=$((n + 1))
        cp -p "$source_dir/$src" "$stage/$n"
        printf 'framework\t%s\t%s\n' "$stage/$n" "$dest" >>"$plan"
      fi ;;
    template)
      n=$((n + 1))
      render "$source_dir/$src" "$stage/$n"
      printf 'template\t%s\t%s\n' "$stage/$n" "$dest" >>"$plan" ;;
    rule) rules="$rules$src $dest"$'\n' ;;
    link) links="$links$src $dest"$'\n' ;;
    ignore) ignores="$ignores$src"$'\n' ;;
    *) echo "Unknown kind in the manifest: $kind" >&2; exit 2 ;;
  esac
done <"$manifest"

hash_of() { git hash-object "$1"; }

# Decide every file before writing any, so a refusal writes nothing.
actions="$stage/actions"
: >"$actions"
conflicts=""
while IFS=$'\t' read -r kind staged dest; do
  target="$repo/$dest"
  new_hash="$(hash_of "$staged")"
  old_hash="$(recorded_hash "$dest")"
  action="" keep_hash="$new_hash"
  if [[ ! -e "$target" ]]; then
    action=wrote
  else
    current="$(hash_of "$target")"
    if [[ "$current" == "$new_hash" ]]; then
      action=same
    elif [[ -z "$old_hash" ]]; then
      if [[ "$force" == true ]]; then action=replaced; else
        conflicts="$conflicts  $dest"$'\n'
        continue
      fi
    elif [[ "$kind" == template ]]; then
      if [[ "$force" == true && "$current" == "$old_hash" ]]; then action=updated; else
        action=yours keep_hash="$old_hash"
      fi
    elif [[ "$current" == "$old_hash" ]]; then
      action=updated
    elif [[ "$force" == true ]]; then
      action=replaced
    else
      action=kept keep_hash="$old_hash"
    fi
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$action" "$kind" "$staged" "$dest" "$keep_hash" >>"$actions"
done <"$plan"

if [[ -n "$conflicts" ]]; then
  echo "These files are already in $repo and were not written by this installer:" >&2
  printf '%s' "$conflicts" >&2
  echo "Nothing was written. Move them away, or run again with --force to overwrite them." >&2
  exit 1
fi

first_install=true
[[ -f "$record" ]] && first_install=false
old_commit="$(record_value source-commit)"

if [[ "$first_install" == true ]]; then
  echo "Installing the Click test framework from App-QA-POC $source_commit into $repo"
else
  echo "Updating the Click test framework in $repo from App-QA-POC ${old_commit:-unknown} to $source_commit"
fi

new_record="$stage/record"
{
  echo "# Written by App-QA-POC's tools/install.sh: what it installed, so that"
  echo "# running it again updates the framework and leaves your files alone."
  echo "source-commit $source_commit"
  echo "app-name $app_name"
  echo "app-project $app_project"
} >"$new_record"

same=0 yours=0
while IFS=$'\t' read -r action kind staged dest keep_hash; do
  target="$repo/$dest"
  case "$action" in
    wrote | updated | replaced)
      mkdir -p "$(dirname "$target")"
      cp -p "$staged" "$target"
      printf '  %-8s %s\n' "$action" "$dest" ;;
    kept) printf '  %-8s %s (edited since it was installed; --force replaces it)\n' kept "$dest" ;;
    yours) yours=$((yours + 1)) ;;
    same) same=$((same + 1)) ;;
  esac
  printf '%s %s %s\n' "$kind" "$keep_hash" "$dest" >>"$new_record"
done <"$actions"
[[ "$same" -eq 0 ]] || echo "  ($same files already up to date)"
[[ "$yours" -eq 0 ]] || echo "  ($yours of your own files left as they are)"

while read -r path link_target; do
  [[ -n "$path" ]] || continue
  if [[ -e "$repo/$path" || -L "$repo/$path" ]]; then
    continue
  fi
  mkdir -p "$(dirname "$repo/$path")"
  ln -s "$link_target" "$repo/$path"
  printf '  %-8s %s -> %s\n' link "$path" "$link_target"
done <<<"$links"

gitignore="$repo/.gitignore"
added_header=false
while read -r line; do
  [[ -n "$line" ]] || continue
  if [[ -f "$gitignore" ]] && grep -qxF "$line" "$gitignore"; then
    continue
  fi
  if [[ "$added_header" == false ]]; then
    if [[ -s "$gitignore" && -n "$(tail -c1 "$gitignore")" ]]; then echo >>"$gitignore"; fi
    printf '\n# Click tests: the Evidence and clicktest explore'"'"'s files\n' >>"$gitignore"
    added_header=true
  fi
  echo "$line" >>"$gitignore"
  printf '  %-8s %s\n' ignore "$line"
done <<<"$ignores"

rule_todo=""
while read -r src dest; do
  [[ -n "$src" ]] || continue
  if [[ ! -e "$repo/$dest" ]]; then
    cp "$source_dir/$src" "$repo/$dest"
    printf '  %-8s %s\n' wrote "$dest"
  elif ! grep -qF "$rule_marker" "$repo/$dest"; then
    rule_todo="$dest: add the standing rule, the first paragraph of $source_dir/$src."
  fi
done <<<"$rules"

cp "$new_record" "$record"
echo "Recorded in $record_name."

if [[ "$first_install" == false && -n "$old_commit" && "$old_commit" != "$source_commit" ]]; then
  old_sha="${old_commit%+local-changes}"
  if git -C "$source_dir" cat-file -e "$old_sha^{commit}" 2>/dev/null; then
    changes="$(git -C "$source_dir" log --oneline "$old_sha..HEAD" -- clicktest lib/clicktest \
      tests/FrontDesk.ClickTests/Shared src/PrComment src/PrComment.Core .github/workflows/click-test.yml \
      .github/workflows/evidence-branch-cleanup.yml .agents/skills/click-test .agents/skills/setup-clicktest tools)"
    if [[ -n "$changes" ]]; then
      echo
      echo "What changed in the framework since $old_commit:"
      printf '%s\n' "$changes" | sed 's/^/  /'
    fi
  fi
fi

todo=()
if [[ "$first_install" == true ]]; then
  t="tests/$app_name.ClickTests"
  todo+=("A Spec: an issue with the Scenarios in one fenced gherkin block, each 'Scenario: AS-<n> <name>' (App-QA-POC docs/tutorial.md, 7.2).")
  todo+=("$t/MainWindowPage.cs: the AutomationIds the Scenarios need and what a user does there. Explore the running app first: ./clicktest explore start --target <Target> (the click-test skill). Add an AutomationId (a WinForms control's Name) to the app where one is missing.")
  todo+=("$t/${app_name}ClickTests.cs: [Category(\"Spec-<n>\")] with the Spec's number, and one test per Scenario, named AS_<n>_...")
  todo+=("$t/${app_name}ClickTestBase.cs: the start state and arguments, if the app reads a file or needs a fixed date (a start data file is also copied next to the tests by the commented block in $t/$app_name.ClickTests.csproj). Otherwise nothing.")
  todo+=("clicktest.config: CLICKTEST_APP_ARGS, if the app takes start arguments (for clicktest explore start).")
fi
[[ -z "$rule_todo" ]] || todo+=("$rule_todo")
if [[ "$first_install" == true && "$tfm" != net8.0-* ]]; then
  sdk="${tfm#net}"
  todo+=("The app targets $tfm: add '${sdk%%-*}.x' as a second line of dotnet-version in .github/workflows/click-test.yml (PrComment keeps 8.0.x).")
fi
[[ "$first_install" == false || -z "$tfm_note" ]] || todo+=("$tfm_note")

if [[ "${#todo[@]}" -gt 0 ]]; then
  echo
  echo "Now fill in:"
  i=0
  for item in "${todo[@]}"; do
    i=$((i + 1))
    echo "  $i. $item"
  done
fi
echo
if [[ "$first_install" == true ]]; then
  echo "Then commit and push, and run: ./clicktest check --target <Target>, then ./clicktest run --target <Target>."
  echo "A pull request that mentions the Spec as #<n> gets the Scenario comment."
else
  echo "Review the changes (git diff), then commit them."
fi
exit 0
