# Research: what beefcake-platform offers

Ticket: [issue 23](https://github.com/phassle/clicktest-framework/issues/23). Serves
[Slice 4](https://github.com/phassle/clicktest-framework/issues/7) and
[Slice 6](https://github.com/phassle/clicktest-framework/issues/13) of
[Map: decisions for the click test demo](https://github.com/phassle/clicktest-framework/issues/19).

Source repo: `Monterro-External/beefcake-platform` (private), cloned with `gh repo clone`
into a scratch directory outside this worktree and inspected at commit
`4e1c458a748ba1548488a76ebb6ace1ac068e41d` on its default branch `develop`
(read 2026-12-02). All line numbers and links below are against that commit; the
repo is private, so the blob links resolve only for someone with repo access.

Vocabulary below follows `GLOSSARY.md` in this repo (**Scenario**, **Click test**,
**Evidence**, **Inner loop**, **Outer loop**, **Target**, **Run command**).

## 1. Member, subscription and check-in data (the SQLite schema)

**Verified**, from
[`src/db/schema.ts`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/src/db/schema.ts):

- It's a single SQLite file (Drizzle ORM), one table per concept, every tenant-scoped
  table carrying a `tenant_id` column (`schema.ts:1-18`, and
  [ADR 0001](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/docs/adr/0001-tenant-id-on-every-table.md)).
- **Members** live in `members` (`schema.ts:93-118`): id, tenant, home site, name,
  email, phone, `status` (`active | blocked | former`), `card_id`, birth year, join date.
- **Subscriptions** live in `subscriptions` (`schema.ts:139-167`), referencing `members`
  and `plans`, with `status` (`pending | active | cancelling | cancelled`), start/end
  dates, binding-until date, cancellation reason. A related `freezes` table
  (`schema.ts:169-189`) holds subscription freezes.
- **Check-in-like data** is `access_events` (`schema.ts:326-352`): tenant, site,
  member, card id, timestamp (`at`), the site-local calendar day, `result`
  (`granted | denied`), `reason`, and `source` (`card | app_qr | front_desk`). A
  companion `access_sync_state` table (`schema.ts:354-365`) tracks per-site sync
  health. Class attendance itself (as opposed to door access) is in `bookings`
  (`schema.ts:214-239`, status `booked | waitlisted | cancelled | attended | no_show`).
- Why SQLite at all: [ADR 0007](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/docs/adr/0007-sqlite-for-now.md)
  — one file at `data/beefcake.db`, chosen so a clone-and-run gives a realistic
  dataset in under a minute; explicitly a stopgap before Postgres.

**Whether any API route exposes it** — verified, and the answer is *not as raw
JSON*. The only HTTP route handlers in the app are:

- [`src/app/(tenant)/app/reports/export/[report]/route.ts`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/src/app/(tenant)/app/reports/export/%5Breport%5D/route.ts) —
  a CSV download of aggregated reports (`churn`, `revenue`, `failed-payments`,
  `classes`, `members`). The `members` report returns *counts* (active, frozen,
  joined-in-window, …), never a row per member.
- [`src/app/(member)/me/calendar/route.ts`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/src/app/(member)/me/calendar/route.ts) —
  an ICS calendar file of the signed-in member's own bookings.
- `src/app/(tenant)/app/intent/ask/route.ts` and `.../intent/usage/route.ts` — the
  AI "intent box" question-answering feature, not a general data API.

Everything else (the `members`, `members/[memberId]`, `payments`, `access` etc.
screens) is a Next.js server component that calls the repository layer
(`src/db/repositories/*.ts`) directly in-process; there is no separate member,
subscription or check-in JSON endpoint a front-desk app or an external test
harness could call. Anything built against this data would read the SQLite file
directly or go through the same repository functions, not through HTTP.

## 2. How the seed works

**Verified**, from
[`src/db/seed/options.ts`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/src/db/seed/options.ts)
and
[`src/db/seed/index.ts`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/src/db/seed/index.ts):

- Run as `npm run db:reset [-- --today YYYY-MM-DD] [--seed STRING] [--scale full|small|tiny] [--quiet]`.
- `--today` (default a pinned date, `2026-08-26`) is the date the generated history
  ends on; every other date in the seed (payment run schedule, class schedule,
  access history window) is computed as an offset from it, so shifting `--today`
  shifts the whole story forward without changing its shape (`options.ts:1-11, 89-103, 142-176`).
- `--seed` (default `"beefcake-2026"`) is the string that keys a deterministic
  pseudo-random generator.
- **Same data on every run, yes** — it is an explicit, documented contract
  ("Determinism is the contract", `index.ts:8-10`) backed by a from-scratch
  `mulberry32` PRNG in
  [`src/lib/rng.ts`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/src/lib/rng.ts):
  `Math.random` is banned under `src/db/seed`, the generator seeds its state from
  the `--seed` string (`createRng`, `rng.ts:65-67`), and every sub-area derives its
  own named child stream (`derive(name)`, `rng.ts:24, 100`) so adding data in one
  area can't shift another area's draws. Given the same `--seed` and `--today`,
  the seed is byte-identical.
- A `seed_meta` single-row table (`schema.ts:430-438`) records which `today`,
  `seed`, `scale` and schema version produced the current database, so a
  generated database is self-describing.

## 3. `docs/testing/pr-evidence.md`

**Verified**, from
[`docs/testing/pr-evidence.md`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/docs/testing/pr-evidence.md):

- **Where the Gherkin lives:** on the Spec issue in Linear (team key `BCPLA`), the
  parent of the implementation sub-issues, in one ` ```gherkin ` block with each
  **Scenario** given a stable id (`AS-1`, …). `specs/<feature>.md` in the repo holds
  only the Playwright test *plan*, never the Gherkin itself — "CI reads scenarios
  only from the Spec issue."
- **How a test is named after its scenario:** a test is tagged with the Spec's id
  (`@BCPLA-<n>`) and its title is set to the scenario's name, id included
  (`@BCPLA-<n>` tag + title match is literally how the matching code finds "the"
  test for a scenario — see §4).
- **How CI matches tests to scenarios:** the job reads every `BCPLA-<n>` mentioned
  in the branch name, PR title or PR description; for each it reads that issue and
  its Linear parent; the parent's (or the issue's own) Gherkin block is the Spec;
  a sub-issue's `Covers: AS-1, AS-3` line says which scenarios *that PR claims*; a
  scenario is matched to a test by title-equals-scenario-name plus the Spec tag.
  Unclaimed-but-shown scenarios are listed as "Not built yet" rather than failing
  the check.

## 4. CI scripts that build the PR comment

**Verified**, from
[`.github/scripts/bdd-pr-comment.cjs`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/.github/scripts/bdd-pr-comment.cjs),
[`.github/scripts/bdd-timeline.cjs`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/.github/scripts/bdd-timeline.cjs),
[`.github/scripts/spec-check.cjs`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/.github/scripts/spec-check.cjs)
and [`.github/workflows/ci.yml`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/.github/workflows/ci.yml):

- **`bdd-pr-comment.cjs`** (364 lines) does the heavy lifting: parses the Gherkin
  off a Linear issue's description (`parseGherkin`), finds linked `BCPLA-<n>`
  tickets in the branch/title/body (`linkedIssueIds`), reads each ticket and its
  parent from the Linear GraphQL API (`fetchIssue`, needs `LINEAR_API_KEY`),
  resolves which Spec and scenarios apply (`resolveSpecs`), and then — this is the
  Playwright-specific part — walks a **Playwright JSON reporter report**
  (`test-results/bdd-results.json`) to find, per scenario, a test whose
  `projectName === 'chromium'`, whose last result has a `video/webm` attachment and
  a `trace` attachment on disk (`evidenceFor`, lines 128-146), and builds a
  per-scenario pass/fail/video/trace line plus a step-timestamp table from a
  timeline file. It writes/updates one PR comment via the GitHub REST API.
- **`bdd-timeline.cjs`** (121 lines) is entirely Playwright-internal: it reads the
  same `bdd-results.json`, and for each `chromium` test result unzips its
  Playwright **trace** file (`unzip -Z1` / `unzip -p`), parses the trace's
  `context-options`, `screencast-frame` and `test.step` ("before") events to
  compute an approximate video timestamp per named test step
  (`chaptersFromTrace`), copies the video, and writes `chapters.json` plus a
  standalone HTML timeline viewer.
- **`spec-check.cjs`** (28 lines) is the one piece that is *not* Playwright-tied:
  it just runs the same Gherkin parser (`parseGherkin` from `bdd-pr-comment.cjs`)
  against a local brief file or a live Linear issue, for `npm run spec:check`.
- **How tied to Playwright:** very. The report format consumed
  (`report.suites[].specs[].tests[].results[].attachments[]`, `projectName`), the
  trace event schema (`screencast-frame`, `test.step`), the `video/webm` content
  type, and the `--project=chromium` / `--grep "(?=.*@acceptance)(?=.*@BCPLA-7…)"`
  invocation built by `specGrep` (`ci.yml` lines ~95-126, ~179-193) are all
  Playwright's own reporter and trace formats. Only the Gherkin-parsing and
  Linear-matching logic (`parseGherkin`, `linkedIssueIds`, `parseCovers`,
  `resolveSpecs`) is runner-agnostic; everything from "find the evidence for this
  scenario" onward assumes a Playwright run happened.

## 5. The `spec-to-scenarios` skill

**Verified**, from
[`.claude/skills/spec-to-scenarios/SKILL.md`](https://github.com/Monterro-External/beefcake-platform/blob/4e1c458a748ba1548488a76ebb6ace1ac068e41d/.claude/skills/spec-to-scenarios/SKILL.md):

- **What it does:** turns a Linear Spec issue into something "Playwright's planner
  agent can plan from" — grills the acceptance criteria (five-question check: user
  can see it, specific, says what must not happen, covers errors, free of vague
  words), writes Gherkin **Scenarios** (happy/edge/error/negative/regression,
  tagged, each with a stable `AS-n` id and a `# Covers: AC1` comment) into the
  ticket, proposes `Covers:` lines on the sub-issues, checks the "environment" (a
  running app, test accounts, test data, mocked outside services), and then hands
  off to the `playwright-test-planner`/`playwright-test-generator`/`playwright-test-healer`
  agents.
- **Where it assumes Playwright**, concretely:
  - Step 1's environment survey literally greps for "a Playwright config, and
    whether it starts the app itself (`webServer`)", a `storageState` saved under
    `playwright/.auth/`, and a "seed test… often `tests/seed.spec.ts`".
  - The handover brief's exact wording to the tester: *"Create a test plan for
    `<ticket-id>` from the Gherkin … using `tests/seed.spec.ts` as the seed… Mock
    services the team does not own instead of calling them"* and *"Playwright
    calls this mocking the network"* (an explanatory aside for a Playwright term).
  - §4 "Environment" names `playwright/.auth/` explicitly as where sign-in state
    is stored.
  - The closing tag-usage examples are literally `npx playwright test --grep …`
    invocations.
  - Expected results are written to be found "by role, label or text" — i.e. DOM
    accessibility semantics — which only exists for a web UI, not for a Windows
    desktop app driven by UI Automation.

## Unverified / out of scope for this pass

- Whether `beefcake-platform`'s front desk screens (`src/app/(tenant)/app/members`,
  `.../access`) are themselves the "front desk app" the ticket's question refers
  to, or a separate app — the ticket text assumes a "front desk app" distinct from
  this repo, and nothing in `beefcake-platform` names one explicitly. Not settled here.
- Whether the `access-provider-a` / `access-provider-b` integrations
  (`src/integrations/access/*`) are live door-access vendors or fakes — not opened
  in this pass; the schema and route evidence above stands regardless.
- Whether other branches of `beefcake-platform` (it was read at `develop`, commit
  `4e1c458`) differ; only this one commit was inspected.
- No part of this repo was inaccessible: `gh repo clone` succeeded and every
  file cited above was read directly.

## Recommendation (for Slice 4 / Slice 6 / the desktop-scenarios question on issue 19)

`beefcake-platform`'s PR-evidence pipeline splits cleanly into a reusable half and
a web-only half:

- **Reusable as-is:** the Linear-reading and Gherkin/`Covers:`-matching logic
  (`parseGherkin`, `linkedIssueIds`, `parseCovers`, `resolveSpecs` in
  `bdd-pr-comment.cjs`) has no dependency on a browser or on Playwright. The same
  approach — ticket names scenarios it claims, CI matches a test by Spec tag +
  scenario-name title — is directly reusable for the **outer loop** in this repo's
  own demo.
- **Not reusable as-is:** everything downstream of "find the evidence" — the
  Playwright JSON-reporter shape, the trace-file **Evidence** extraction
  (`bdd-timeline.cjs`), and the `spec-to-scenarios` skill's assumptions
  (`playwright/.auth/`, `tests/seed.spec.ts`, role/label/text locators) — is
  Playwright-/browser-specific and does not carry over to a **Click test** against
  a Windows .exe **Target**. A desktop **Run command** will need its own evidence
  format (e.g. a screenshot or recording path plus a step log) and its own
  scenario-to-test matching, built on the same tagging idea but not on Playwright's
  trace/video attachment schema.
- This confirms, rather than settles, the open item on issue 19 ("Scenarios for
  desktop: a desktop variant of `spec-to-scenarios`, or the existing one made
  independent of Playwright. Hangs on the binding decision.") — the Gherkin/Covers/
  tag layer can be shared, but the planner-agent and evidence-capture halves need a
  desktop-specific replacement once the click-test binding (Slice 5) is chosen.
