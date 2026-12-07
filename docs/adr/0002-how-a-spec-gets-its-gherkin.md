# How a Spec gets its Gherkin

> **2026-12-07:** the skill now has a route for a web app and one for a Windows desktop app (version 0.2.0, changed in `phassle/skills`), and the installed copy here is updated. The hand substitutions described below are no longer needed, and `docs/proposals/spec-to-scenarios-desktop.md` is removed.

**Context.** The map ([ticket 19](https://github.com/phassle/clicktest-framework/issues/19))
and the Spec ([issue 40](https://github.com/phassle/clicktest-framework/issues/40),
"Scenarios and binding") said this repo would write its own
`spec-to-scenarios` skill, independent of beefcake's Playwright-based one, to
turn a Spec's criteria into Gherkin Scenarios with stable ids. That plan was
open in [ticket 35](https://github.com/phassle/clicktest-framework/issues/35)
("Is the Gherkin written by a desktop variant of beefcake's
`spec-to-scenarios`, or by the existing skill made independent of
Playwright?") and closed without a final answer recorded here.

Before this ticket, a skill named `spec-to-scenarios` was installed from
`phassle/skills` (commit `6c08e8df4de61c0a2f672c2cf6c3a38f9aa76da6`,
`skills/other/spec-to-scenarios/SKILL.md`) and already used once, by hand,
to produce Spec #40's twelve Scenarios (`AS-1` to `AS-12`) and
`specs/40-brief.md`. [Ticket 51](https://github.com/phassle/clicktest-framework/issues/51)
asked whether to keep using that installed skill or still write a new one,
and to record the answer here.

**Decision.** Keep using the installed `spec-to-scenarios` from
`phassle/skills`. This repo does not write its own `spec-to-scenarios`
skill. The plan recorded in the Spec and in ticket 35 is superseded by this
ADR.

**Why.** The installed skill already produced a working, usable result for
Spec #40 on its first use: twelve Scenarios with stable `AS-n` ids, each with
a `# Covers: AC-n` line, each carrying the `@Spec-40` tag plus an area tag and
exactly one type tag, matching this repo's own binding rules from
[ticket 29](https://github.com/phassle/clicktest-framework/issues/29). Writing a
second skill from scratch to save three fixable mismatches (below) would cost
more than fixing them, and `phassle/skills` is this project's own skill
source, so fixes to it benefit every future installer, not just this repo.

**Considered options**

- **Write a new, desktop-only `spec-to-scenarios` skill in this repo**, as
  the Spec originally said. Rejected: it would duplicate most of the
  installed skill's logic (the Ticket → Criteria → Scenarios → Environment
  chain, the red-card/grilling process, the brief format) to fix what turned
  out to be three narrow, nameable gaps.
- **Keep the installed skill unchanged and work around its gaps by hand on
  every run.** Rejected as the steady state, though it is what happened on
  the first run: it does not scale past one Spec, and it leaves the same
  three gaps for the next person.
- **Keep the installed skill, add the agent docs it already knows how to
  read, and propose the remaining fixes upstream.** Chosen. It fixes what a
  local file can fix (the tracker and the glossary path) immediately, and
  routes what only the skill's own text can fix (the Environment step's
  wording, the handover request's addressee) to its actual owner,
  `phassle/skills`, as `docs/proposals/spec-to-scenarios-desktop.md`.

**What the dry walk-through showed (ticket 51, 2026-12-02).** The installed
skill cannot be run start-to-end here yet — there is no destination decision
to make (Spec #40's Gherkin is already agreed) and no front desk app to
re-verify the environment against — so this ticket walked its five steps
against Spec #40 and the new `docs/agents/*.md` instead of a live run:

| Step | Walk-through finding |
|---|---|
| 1. Destination | With `docs/agents/issue-tracker.md` in place, the skill resolves the tracker (GitHub, `gh` CLI, native dependencies) without asking. `docs/agents/domain.md` resolves the glossary to `GLOSSARY.md` at the root and architecture decisions to `docs/adr/`, overriding the skill's own stray hardcoded `docs/domain-glossary.md` line (proposed for removal upstream; see the proposal doc). |
| 2. Criteria | Unaffected by the desktop/web difference; AC1–AC3 in Spec #40 already read as concrete, verifiable, unambiguous criteria. |
| 3. Scenarios | Every existing `Then` already names a window-visible outcome ("the results include...", "the subscription status shows...", "the app shows...") rather than a database or HTTP fact, and every `Given` names a state the fixture can meet: `--today` plus the seeded cast for "the front desk app is open on `<date>`", and a prior UI action (search, select, an earlier check-in) for the compound Givens. No Scenario assumes authentication, multi-session state, or anything else the fixture cannot produce. This is the check ticket 51's acceptance criteria asked for; it already held before this ticket and needed no rewrite. |
| 4. Environment | As written, this step inspects Playwright configuration, a seed test and a `webServer` command — none of which exist in this repo. The desktop equivalents are the Readiness check (`clicktest check`, read-only, reports whether a Target can run Click tests) and the app's launch arguments (`--database <path> --today <date>`), plus the per-test fixture copy in place of a seed test. Applying that substitution by hand to Spec #40: App is still missing (no front desk app yet, only the trivial app), Data is still missing (no fixture file with the five-member cast yet), and the Target is unverified for running Click tests specifically (the Azure scripts exist as of this ticket, but the Run command's `ssh://` mode is not yet built — tickets 43/44). None of this blocks the Spec; it is exactly the state the Spec's own build order expects at this point (steps 2 and 4 still open). The skill's own wording does not yet make this substitution on its own; that is the proposal's second item. |
| 5. Save and hand over | `specs/40-brief.md` already names the destination, holds the agreed Gherkin read back from the issue, and ends with a handover request. That request already says "following the click-test skill" rather than assuming a Playwright planner, but names no dependency; this ticket adds one, since `click-test` is not built yet ([ticket 48](https://github.com/phassle/clicktest-framework/issues/48)). The skill's own template for this request is still Playwright-worded; the brief's wording already deviates from it by hand, which is the proposal's third item. |

**Consequences.** `docs/agents/issue-tracker.md` and `docs/agents/domain.md`
now exist so the next run of `spec-to-scenarios` (on a new Spec, or a change
to this one) finds the tracker and the glossary without asking. The
Environment step and the handover request still need a person (or an agent
following this ADR) to substitute the Readiness check, the launch arguments
and the `click-test` skill's name by hand until
`docs/proposals/spec-to-scenarios-desktop.md` is filed against
`phassle/skills` and acted on there; this repo's installed copy is not
patched locally, per ticket 51's limits. `specs/40-brief.md` is updated
alongside this ADR to spell out the Environment substitution and the
`click-test` dependency explicitly, so the next reader does not have to
redo this walk-through.
