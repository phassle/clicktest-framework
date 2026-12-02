# Proposal for phassle/skills: let `spec-to-scenarios` fit a desktop Spec

Ready to file as an issue on `phassle/skills`. Found while fitting the
installed copy of `spec-to-scenarios` (`skills/other/spec-to-scenarios/SKILL.md`,
commit `6c08e8df4de61c0a2f672c2cf6c3a38f9aa76da6`) to a desktop Spec in
`phassle/App-QA-POC` (that repo's ticket #51). Do not file this against the
installed copy itself; the installed copy is not edited by that ticket.

## Title

`spec-to-scenarios`: generalize the Environment step and the handover request
beyond Playwright/web, and drop the hardcoded glossary-path override

## Problem

`spec-to-scenarios` was written for a Playwright/web project and carries three
assumptions that do not hold for a desktop Spec (a Windows `.exe` app driven
by UI Automation rather than a browser):

1. **Required-skills section hardcodes a glossary path override.** It reads:

   > Follow `docs/agents/domain.md` when resolving their default glossary
   > paths: in this repo, `docs/domain-glossary.md` replaces `GLOSSARY.md`,
   > and architecture decisions live in `docs/adr/`.

   The `docs/domain-glossary.md` clause is specific to whatever repo this was
   last adapted for; it is wrong for any other installer, including
   `phassle/App-QA-POC`, whose glossary genuinely lives at `GLOSSARY.md`
   (`docs/agents/domain.md`'s own generic template already says so). The
   skill should defer entirely to `docs/agents/domain.md` and say nothing
   about which path that file will name.

2. **Step 4 (Environment) is worded for a browser app.** It says to "Inspect
   Playwright configuration, the seed test, fixtures/personas, app address,
   existing Gherkin, tags and any CI scenario parser," and talks about a
   `webServer` command and accounts/personas. A desktop Spec has none of
   these. The equivalent facts for a desktop Spec in this family of repos are:

   - **App:** whether the app and its window exist yet, and its launch
     arguments (e.g. `--database <path> --today <date>` in
     `phassle/App-QA-POC`) in place of an app address.
   - **Start state / seed:** a fixture file copied per run, in place of a
     seed test and `webServer`.
   - **Readiness:** whether the machine that will run the Click tests can
     run them at all — in `phassle/App-QA-POC` this is `clicktest check`
     (the Readiness check), with no web equivalent in the current wording.

   The step should name these as the desktop equivalents to check, selected
   by what the repo's own Run/Readiness tooling documents (read from a
   project doc, the same way `docs/agents/domain.md` is already read),
   rather than assuming Playwright.

3. **The handover request (end of step 5) is addressed to a Playwright
   planner.** Its fixed wording ("Use user-facing locators and web-first
   assertions... Follow the environment and CI evidence contract") assumes a
   browser test-writing skill downstream. For a desktop Spec the downstream
   skill is a click-test skill (in `phassle/App-QA-POC`, the planned
   `click-test` skill, not yet built there — see that repo's ticket #48); the
   request text should name whichever test-writing skill the installing
   repo's own docs point at, not assume Playwright.

## Proposed fix

- Required-skills section: replace the hardcoded `docs/domain-glossary.md`
  clause with "Follow `docs/agents/domain.md` for the glossary path and
  architecture-decision location it names; do not assume a specific path
  here."
- Step 4: add a UI-family-neutral framing — ask for "how to tell the
  environment is ready to run the test (a Readiness check, a health check, or
  the app/server simply existing)" and "how the app is started and what
  state it starts in (launch arguments and a fixture, or an address and a
  seed test)" — before the current Playwright-specific inspection list, which
  becomes one example among others rather than the only path.
- Step 5's handover-request template: parameterize the test-writing skill's
  name instead of hardcoding Playwright wording, and read it from the
  project's own docs (the same place the tracker and glossary paths are
  read from) rather than assuming one family of test tool.

## Evidence this is needed

`phassle/App-QA-POC` ticket #51 did a dry walk-through of this skill against
its Spec #40 (front desk check-in) and its new `docs/agents/issue-tracker.md`
/ `docs/agents/domain.md`. The tracker and glossary steps worked once those
two files existed. Steps 4 and 5 could not be satisfied as literally written
because there is no Playwright config, no `webServer`, and no web planner in
that repo; the operator had to substitute the Readiness check, the app's
launch arguments, and (by name, since it doesn't exist yet) the `click-test`
skill by hand, each time, rather than the skill doing it. That repo's
`docs/adr/0002-*.md` records this walk-through in full.

## Out of scope for this proposal

Changing `implement-spec`, `tdd`, or any other upstream skill; building the
`click-test` skill itself (a separate, already-tracked piece of work in the
installing repo).
