# MCP server verdict, and what building AS-2 blind showed

**Context.** [Ticket #38](https://github.com/phassle/clicktest-framework/issues/38) asked whether the four explore scripts and the `click-test` skill (built by [ticket #48](https://github.com/phassle/clicktest-framework/issues/48), [ADR 0009](0009-click-test-pattern-and-explore-scripts.md)) are enough for an agent to find its way in the running app, or whether an MCP server is needed, and said the rule that decides it is in this ticket, #49: "concretely, ticket #49 building AC2/AS-2 (subscription status) blind" (ADR 0009, "Where the MCP question stands"). This ticket built AC2 (See a member's subscription status) and its four Scenarios (AS-2, AS-7, AS-8, AS-9) from the Spec's Gherkin alone, with no element names supplied by a person beyond what the Scenario text and the already-built `FrontDeskForm` controls (`SearchTextBox`, `SearchButton`, `ResultsDataGridView`, named by ticket 46) already carried — `SubscriptionStatusLabel` is this ticket's own addition, named by its own code, not read off a person.

## Verdict: no MCP server is needed

The explore scripts, as built by ticket #48 with no changes required to their own code, were enough to find every element and try every interaction AC2's four Scenarios needed. The one real gap found during the build was a gap in the `click-test` skill's *written guidance*, not in the scripts' *capability* — see "What changed" below — and the scripts themselves surfaced a genuine application bug (see "What the build showed") before a single Click test was written, which is itself evidence of their worth, not a case against them.

## The explore log

Every call made while building this ticket, in order, each against the real Target (`vm-appqapoc-01`) with `CLICKTEST_TARGET=ssh://agent@vm-appqapoc-01`:

| # | Call | What it told me |
|---|---|---|
| 1 | `clicktest check` | Target ready, resolution 1024x768. |
| 2 | `explore-app.sh start --database fixtures/front-desk/front-desk.db --today 2026-01-15` | Started (process 9312). |
| 3 | `explore-tree.sh` | `FrontDeskForm`, `SearchTextBox`, `SearchButton`, `ResultsDataGridView` (empty, no rows yet); no `StatusLabel` or `SubscriptionStatusLabel` in the dump at all — both have empty text at this point, the known empty-`Label` UI Automation visibility gap (`docs/known-limitations.md`, found by ticket #48) applying again to the new label, as expected. |
| 4 | `explore-act.sh --id SearchTextBox --action type --text "Anna Lindqvist"` | `OK`. |
| 5 | `explore-act.sh --id SearchButton --action click` | `OK`. |
| 6 | `explore-tree.sh` | One result row appeared (`Row 0`, with transient numeric `AutomationId`s on its header and cells — not stable, never used in the page object). Unexpectedly, `SubscriptionStatusLabel` already read `"Active"`, although nothing had selected a row yet. This is the real finding: see "What the build showed." |
| 7 | *(code fix: `FrontDeskForm`, `CurrentCellChanged` not `SelectionChanged`; rebuilt)* | — |
| 8 | `explore-app.sh stop` then `explore-app.sh start ...` (process 5588) | Restarted with the fix, sending the current working tree (ADR 0009: explore's `ssh://` mode needs no push). |
| 9 | `explore-act.sh` type `"Anna Lindqvist"` + click `SearchButton` | `OK`, `OK`. |
| 10 | `explore-tree.sh` | `SubscriptionStatusLabel` absent again (empty) right after the search, before any selection — confirms the fix. |
| 11 | `explore-act.sh --id 424094363 --action click` (the transient id of Row 0's "Name" cell, read from call 10's dump) | `OK` — answers the open question: a grid row has no stable `AutomationId` (ticket 31's own rule), but the Invoke pattern on one of its cells still finds and acts on it directly. |
| 12 | `explore-tree.sh` | `SubscriptionStatusLabel` now reads `"Active"` — the click both selected the row and moved `CurrentCell`, which is what the label tracks. |
| 13 | `explore-act.sh --id SubscriptionStatusLabel --action read` | `"Active"`. |
| 14 | Repeat 9/11/13 for `"Erik Holm"` | Read value `"Frozen"` after clicking that row's cell. |
| 15 | Repeat 9/11/13 for `"Sara Nyberg"` | Read value `"Cancelling, ends 2026-01-31"`. |
| 16 | Repeat 9/11/13 for `"Johan Berg"` | Read value `"No active subscription"`. |
| 17 | `explore-app.sh stop` | Cleaned up. |

Every one of AC2's four shown values (Active, Frozen, Cancelling with its date, No active subscription) was seen live, through the explore scripts alone, before a single line of Click test code was written.

## What the build showed

**A real app bug, found by exploring, not by a Click test.** Call 6 above showed `SubscriptionStatusLabel` already displaying a status before any row had been deliberately selected. The cause: `DataGridView.SelectionChanged` tracks the grid's *Selected* rows/cells, not `CurrentRow`. `PerformSearch`'s own `ClearSelection()` (added to keep "selects" a deliberate action, not a side effect of WinForms auto-selecting a freshly populated grid's first row) deselects but leaves `CurrentCell` untouched, so the handler still read the stale `CurrentRow`; the following `CurrentCell = null` then raised no `SelectionChanged` at all, since no *Selected* state changed by it. Switching to `CurrentCellChanged` (which fires exactly when `CurrentRow` itself changes, including to null) fixed it, confirmed by re-exploring (call 10). This is exactly what ticket #38 hoped exploring would catch: a mismatch between what the code's events are named and what they actually track, found by looking at the running app rather than reading the form's source and assuming.

**Selecting a grid row with no id of its own.** Ticket 31's convention is that rows are found by content, never by id — correct for reading a row (`HasResult` already did this), but it leaves open how a test *acts on* one. Confirmed live (calls 11, 14–16): the same Invoke pattern the skill already recommends for a button works on a `DataGridViewCell` too, and does not depend on the app window being foregrounded — unlike a simulated click at screen coordinates, which [ADR 0009](0009-click-test-pattern-and-explore-scripts.md) already found unreliable for exactly that reason (`SetForegroundWindow` failing against a session another agent or a Remote Desktop user holds). `FrontDeskWindow.SelectMember` (`tests/FrontDesk.ClickTests/FrontDeskWindow.cs`) is the page object built on this: find the row by its Name cell's value, then `.Patterns.Invoke.PatternOrDefault?.Invoke()` on that cell — not `.Click()`/`.DoubleClick()`.

## What changed in the skill

No change to the four explore scripts: `explore-act.sh`'s existing `--id <AutomationId> --action click` mechanism worked unmodified on a grid cell, once its (transient, session-generated) `AutomationId` was read from a tree dump — nothing about grid content required a new script or a new flag.

The `click-test` skill's step 3 ("Write or extend the page object") said rows are found by content but not *how to act* on one once found, which cost several of the log's live round-trips (calls 6–12) to work out by trial. Added one paragraph there naming the Invoke-pattern-on-a-cell approach directly, with `FrontDeskWindow.SelectMember` as the worked example, and bumped the skill's `metadata.version` to `0.2.0`. `skills-lock.json` does not track `click-test` (it has no entry for it) since the skill is authored in this repo, not pulled from an external source, so no lock update was needed.

## Considered options

- **Build an MCP server now**, per ticket #38's "evaluate... in the order in the ticket" fallback. Rejected: the trial this ticket exists to run found no capability gap an MCP server would have closed — every Scenario's elements were found and acted on with the scripts as they already stood, and the one genuine difficulty (selecting a row) was answered by existing UI Automation patterns the scripts already exercise for buttons and text boxes, not by a missing capability the scripts lack access to.
- **Leave the grid-row-selection gap undocumented**, treating ticket 49's own discovery as a one-off. Rejected: the same trial-and-error would recur for every future window with a grid (ticket #52's check-in, at least), for no reason once the pattern is known and cheap to write down.

## Consequences

- `FrontDeskForm` uses `CurrentCellChanged`, with a code comment recording why `SelectionChanged` was wrong for this purpose, so a future control added to this window does not repeat the mistake.
- `.agents/skills/click-test/SKILL.md` (symlinked from `.claude/skills/click-test/SKILL.md`) step 3 now says how to select a grid row by content; this ADR is the record of the live evidence behind that addition.
- Per ticket #38's own rule, the MCP question is now settled for this Spec: no server is built, and no further evaluation is scheduled unless a later ticket's own exploration finds a capability gap this one did not.
