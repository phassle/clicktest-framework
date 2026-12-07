# Differences between beefcake's implement-spec and Matt Pocock's

Research for issue [#24](https://github.com/phassle/clicktest-framework/issues/24), serving
[Map: decisions for the click test demo](https://github.com/phassle/clicktest-framework/issues/19) and
[Slice 6: unchanged implement-spec builds a feature, green in both loops](https://github.com/phassle/clicktest-framework/issues/13).

## Verified facts

### The three copies, exactly identified

| Copy | Repo | Path | Commit / ref | Source |
|---|---|---|---|---|
| Upstream | `mattpocock/skills` | `skills/engineering/implement-spec/SKILL.md` | `fe3b143d813e0d9f0b22531e4e4c5f239745d643` | <https://github.com/mattpocock/skills/blob/fe3b143d813e0d9f0b22531e4e4c5f239745d643/skills/engineering/implement-spec/SKILL.md> |
| This repo (App‑QA‑POC) | `phassle/clicktest-framework` | `.agents/skills/implement-spec/SKILL.md` (`.claude/skills/implement-spec` is a symlink to it) | commit `6c57b302f5714089b98a90beb878a583ad03cc08` | <https://github.com/phassle/clicktest-framework/blob/6c57b302f5714089b98a90beb878a583ad03cc08/.agents/skills/implement-spec/SKILL.md> |
| beefcake-platform | `Monterro-External/beefcake-platform` | `.agents/skills/implement-spec/SKILL.md` (same symlink pattern) | commit `7a2f4730a1d49a88ed359f4007255ab84cd7fac6` (latest touching this file) | <https://github.com/Monterro-External/beefcake-platform/blob/7a2f4730a1d49a88ed359f4007255ab84cd7fac6/.agents/skills/implement-spec/SKILL.md> |

`skills-lock.json` in **both** repos records the same upstream pin for `implement-spec`:

```json
"implement-spec": {
  "commit": "fe3b143d813e0d9f0b22531e4e4c5f239745d643",
  "computedHash": "c3474ef320861d793e8b30d41fbdd2cb0ceaa1081bb5c81b7f26c455eb776573",
  "skillPath": "skills/engineering/implement-spec/SKILL.md",
  "source": "mattpocock/skills",
  "sourceType": "github"
}
```
(App‑QA‑POC: <https://github.com/phassle/clicktest-framework/blob/6c57b302f5714089b98a90beb878a583ad03cc08/skills-lock.json>;
beefcake-platform, same entry: <https://github.com/Monterro-External/beefcake-platform/blob/c7d9be4582bd206e0382eddfe320dbbacad186af/skills-lock.json>)

### clicktest-framework vs. upstream: byte-identical

Diffing this repo's `.agents/skills/implement-spec/SKILL.md` against the upstream file at the
pinned commit `fe3b143d813e0d9f0b22531e4e4c5f239745d643` produces **no differences** (`diff`
exit code 0). The companion file `.agents/skills/implement-spec/agents/openai.yaml` is also
unmodified relative to upstream. This repo's copy is exactly what the lock file claims: an
untouched pull of upstream at that commit, consistent with the map's standing constraint that
`implement-spec` stays unchanged.

### beefcake-platform vs. upstream: diverged, and its own lock file is stale

beefcake-platform's actual `.agents/skills/implement-spec/SKILL.md` content does **not** match
the commit/hash recorded in its own `skills-lock.json`, even though that lock entry is
byte-identical to App‑QA‑POC's. Two local, hand-written edits were committed straight to the
skill file *after* the last sync, without updating `skills-lock.json`:

1. **`c7d9be4582bd206e0382eddfe320dbbacad186af`** (2026‑12‑01T10:00:20Z) — *"Update agent skills
   and link `.claude/skills` to `.agents/skills`"*, via `npx skills@latest update`. This is the
   commit that last wrote the `implement-spec` entry into `skills-lock.json`, and it left the
   skill content identical to upstream at that point.
   (<https://github.com/Monterro-External/beefcake-platform/commit/c7d9be4582bd206e0382eddfe320dbbacad186af>)

2. **`eee86558c5e8107d81a1637b9c86493d0fd526c4`** (2026‑12‑01T15:10:15Z) — *"Guard the agent
   environment against the BCPLA-85 retro findings"*. This commit edits
   `.agents/skills/implement-spec/SKILL.md` directly (not through the skills sync tool — it does
   **not** touch `skills-lock.json`) and adds two behavioural changes (diff below). The commit
   message states the intent explicitly: *"implement-spec waits for bot reviews after marking the
   PR ready; code-review's Spec axis checks what must hold before a confirm path is enabled."*
   `BCPLA-85` is referenced as the originating retro ticket; it lives in beefcake's private
   Linear workspace and was **not accessible** to this research (see Unverified, below).
   (<https://github.com/Monterro-External/beefcake-platform/commit/eee86558c5e8107d81a1637b9c86493d0fd526c4>)

3. **`7a2f4730a1d49a88ed359f4007255ab84cd7fac6`** (2026‑12‑01T16:16:47Z) — *"Skip the last retry
   sleep; resolve verified review threads in implement-spec"*. A follow-up refinement to the same
   step, again editing the skill file directly with no `skills-lock.json` change.
   (<https://github.com/Monterro-External/beefcake-platform/commit/7a2f4730a1d49a88ed359f4007255ab84cd7fac6>)

Confirming the drift independently of the diff: the actual file's SHA-256 is
`90d14d645b848e2d3f4d6a57f3ae4f382698433a4f333f2fa79201acbde93762`, which does not match the
`computedHash` (`c3474ef320861d793e8b30d41fbdd2cb0ceaa1081bb5c81b7f26c455eb776573`) still recorded
in beefcake's `skills-lock.json`.

### The exact diff (upstream/clicktest-framework → beefcake-platform, current)

```diff
 4. Use a fresh **implementer subagent** for each ticket, each in its own worktree on its own branch. Each implementer subagent:
    - confirms its worktree is based on the integration branch before starting, and resets onto it if not;
    - calls the Skill tool with `tdd` to build the ticket;
-   - merges the integration branch tip into its own branch before reporting done
+   - merges the integration branch tip into its own branch before reporting done;
+   - ends its commits with the attribution line from its own system reminder (the brief names none, so a model switch mid-run stays correct)

 5. Once an **implementer subagent** completes, merge its work to the integration branch with a **merger subagent**.
 ...
 7. Once all tickets are complete, call the Skill tool with `code-review` on the integration branch. Fix all issues raised by the code review in a single fresh **implementer subagent**.

-8. If a draft PR exists, mark it ready for review. Otherwise, resolve each ticket the way the issue tracker closes work, and report the integration branch.
+8. If a draft PR exists, mark it ready for review, then wait for every check and bot review on it to finish (`gh pr checks <n> --watch`, then the PR's reviews and inline comments). Hand every unresolved review finding to one fresh **implementer subagent**, as in step 7, resolve each review thread once its fix is verified (a push does not resolve it), hand any thread that needs a reviewer's decision to the user, and repeat until every check is green, no change is requested and no review thread is unresolved. Otherwise, resolve each ticket the way the issue tracker closes work, and report the integration branch.

 9. Clean up all **implementer subagent** worktrees.
```

Nothing else in the file differs. `agents/openai.yaml` is identical in both repos (frontmatter
only: display name, short description, `allow_implicit_invocation: false`).

### What each difference changes in behaviour

1. **Per-subagent commit attribution (step 4).** Upstream/App‑QA‑POC implementer subagents merge
   the integration branch tip before reporting done, with no requirement on how they attribute
   their own commits. beefcake's version additionally requires each implementer subagent to end
   its commits with the attribution line from *its own* system reminder, explicitly so that a
   model switch mid-run (e.g. a different model picking up a later ticket) still produces
   correctly attributed commits instead of carrying over a stale or generic attribution line.

2. **Post-ready-for-review PR loop (step 8).** Upstream/App‑QA‑POC's `implement-spec` stops at
   "mark the draft PR ready for review" — everything after that (CI, human/bot review, merging)
   is left to the normal PR process outside the skill. beefcake's version keeps the orchestrating
   agent in the loop after that point: it watches checks (`gh pr checks <n> --watch`), reads bot
   and human reviews and inline comments, routes every unresolved finding to a fresh implementer
   subagent (same pattern as step 7's code-review fixups), marks a thread resolved only once its
   fix is verified (since beefcake's workflow treats a push alone as not resolving a thread),
   escalates any thread that needs a human judgment call to the user, and repeats the whole cycle
   until checks are green and no thread is open. Net effect: in beefcake, `implement-spec` does
   not hand off to humans at "ready for review" — it keeps driving the PR to a mergeable, reviewed
   state itself.

## Recommendation

- **App‑QA‑POC should keep its `implement-spec` copy exactly as pinned.** It is verified
  byte-identical to upstream `mattpocock/skills@fe3b143d813e0d9f0b22531e4e4c5f239745d643`, which
  matches the map's (#19) standing constraint that `implement-spec` stays unchanged. No action
  needed here.
- **Do not copy beefcake's two customizations into this repo** as part of resolving this ticket —
  they exist to satisfy beefcake-platform's own PR/CI/review process (bot reviews, long-running
  checks) and a specific retro finding (`BCPLA-85`) that has no analogue here yet. If a future
  ticket decides App‑QA‑POC needs an equivalent (e.g. once Slice 6's outer loop exists and this
  repo opens real PRs with required checks), the two-commit diff above is the exact, ready-made
  reference to port from, with its rationale already written down in beefcake's commit messages.
- Separately (out of scope for this ticket, flagged for visibility): beefcake-platform's own
  `skills-lock.json` is now stale for `implement-spec` — it still claims an unmodified upstream
  pin while the file has been hand-edited twice since the last sync. That is a inconsistency in
  *their* repo's bookkeeping, not this one's; this research does not touch beefcake-platform.

## Unverified

- **`BCPLA-85`**, the retro ticket beefcake's commit `eee86558` says it is "guarding the agent
  environment against" — this is an identifier into beefcake's private Linear workspace. It was
  not reachable with the tools available to this research (no Linear MCP/API access configured
  for that workspace), so the *reason* the retro flagged this specific gap could not be
  independently confirmed beyond what the commit message itself states.
- Whether beefcake's `skills-lock.json` staleness for `implement-spec` is a deliberate, known
  trade-off by that repo's maintainers or an oversight. The commit history shows the edits were
  made directly and deliberately (clear commit messages, no accompanying lock update), but no
  beefcake-platform issue, PR description, or doc was found that explicitly says "yes, we are
  choosing to let the lock drift for this skill." Nothing in `beefcake-platform`'s `AGENTS.md` or
  `CODING_STANDARDS.md` was checked in enough depth to rule out a documented policy on this —
  flagging rather than asserting either way.
- Whether a newer upstream commit than `fe3b143d813e0d9f0b22531e4e4c5f239745d643` exists today
  that already incorporates behavior similar to beefcake's step-8 change. The most recent commit
  touching `implement-spec/SKILL.md` upstream at research time was `fe3b143d` itself
  (2026‑11‑30), i.e. both repos are pinned to upstream's current tip; no newer commit was found,
  but this is time-sensitive and should be re-checked if this file is read much later.
