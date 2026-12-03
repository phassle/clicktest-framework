#!/usr/bin/env bash
# Verifies that the installed copies of implement-spec and tdd are
# byte-identical to the upstream source the Spec names (Spec 40, "The
# agent": "implement-spec is mattpocock/skills,
# skills/engineering/implement-spec/SKILL.md, at commit
# fe3b143d813e0d9f0b22531e4e4c5f239745d643. It is not changed, and neither
# is tdd or any other upstream skill."). Not run by tests/run.sh (its name
# does not end in _test.sh): it needs network access to raw.githubusercontent.com,
# so it is a demonstration to run and record by hand (Spec 40, "Testing
# Decisions", Seam 4: demonstrated and documented, not automated, for the
# same reason a real Target's own contract is), not a check every push
# should depend on.
#   bash tests/repo/verify_skills_byte_identical.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
commit="fe3b143d813e0d9f0b22531e4e4c5f239745d643"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

failures=0

verify() {
  local skill_name="$1"
  local upstream_path="$2"
  local upstream_url="https://raw.githubusercontent.com/mattpocock/skills/$commit/$upstream_path"
  local upstream_file="$tmp_dir/$skill_name.md"

  echo "== $skill_name (mattpocock/skills@$commit:$upstream_path) =="
  if ! curl -fsSL "$upstream_url" -o "$upstream_file"; then
    echo "FAIL: could not fetch $upstream_url"
    failures=$((failures + 1))
    return
  fi

  local ok=1
  for local_path in "$repo_root/.agents/skills/$skill_name/SKILL.md" "$repo_root/.claude/skills/$skill_name/SKILL.md"; do
    if ! diff -q "$upstream_file" "$local_path" >/dev/null 2>&1; then
      echo "FAIL: $local_path differs from upstream"
      diff "$upstream_file" "$local_path" || true
      ok=0
    fi
  done

  if [[ "$ok" -eq 1 ]]; then
    echo "PASS: both installed copies are byte-identical to upstream (sha256 $(shasum -a 256 "$upstream_file" | cut -d' ' -f1))"
  else
    failures=$((failures + 1))
  fi
}

verify "implement-spec" "skills/engineering/implement-spec/SKILL.md"
verify "tdd" "skills/engineering/tdd/SKILL.md"

if [[ "$failures" -eq 0 ]]; then
  echo "PASS: every checked skill is byte-identical to its named upstream source"
else
  echo "$failures skill(s) differ from upstream"
fi
exit "$failures"
