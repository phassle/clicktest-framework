---
name: click-test
description: "Write and run the Click test for a Scenario, against the real running app: explore it first, find or add AutomationIds, follow the page object pattern. Use after a ticket's unit tests are green and its Covers: line names a Scenario, or whenever a Click test needs writing or running."
metadata:
  version: 0.4.0
---

# Click test

One ordinary NUnit test per Scenario, driving the app's real UI through FlaUI. `AGENTS.md`'s standing rule is what sends you here: unit tests first with TDD, then this skill, for every Scenario on the ticket's `Covers:` line.

**Worked example** for everything below: `tests/FrontDesk.ClickTests/FrontDeskWindow.cs` (the page object) and `tests/FrontDesk.ClickTests/FrontDeskClickTests.cs`'s `AS_1_Search_for_a_member` (the test). Read both before writing a new one of either.

## 1. Explore the running app first

Never guess an `AutomationId` or a control's behaviour from the source alone. Start the app with the Scenario's own start state and look at it with `./clicktest explore`, from the repo root. `start` takes `--target <local|ssh://user@host[:port]>`, falling back to `CLICKTEST_TARGET`; the other actions act on the app `start` started.

1. `./clicktest explore start [-- <app arguments...>]` starts the app with the Scenario's "Given" state. With nothing after `--`, the app gets `CLICKTEST_APP_ARGS` from `clicktest.config`: here the front desk app on the fixture, open on 2026-01-15, the Click tests' date. For another start state pass the app's own arguments after `--`, as they are: "The front desk app is open on `<date>`" is `-- --database copy:fixtures/front-desk/front-desk.db --today <date>`. Over ssh:// it sends your working tree, uncommitted changes included. `./clicktest explore stop` ends it; always stop what you start.
   - An app that writes to a file, as the front desk app writes check-ins to its database, gets `copy:<repo-relative path>`: `start` replaces it with the path of a copy made for the session (it prints `Copy: <path>`), and `stop` removes the copy. The checked-in file is never changed.
2. `./clicktest explore tree [--out <path>]` dumps the UI Automation tree (control type, name, `AutomationId`, enabled state, bounds) and prints it. The `AutomationId` values a page object needs come from here.
3. `./clicktest explore screenshot [--out <path>]` brings back a screenshot of the app window, so you can see what the tree describes. Read the image after fetching it.
4. `./clicktest explore act --id <AutomationId> --action click|type|read [--text <value>]` tries one interaction before you write it into a test: type into a box, click a button, read a label or a value. `--text ''` clears a field.

Do this live, against a real Target. A `Label` with empty text does not appear in the tree and cannot be found by `act`: if a Scenario's control is missing, check whether its text is empty right now before concluding the id is missing.

## 2. Find or add the `AutomationId`

Every window, every control a user acts on, and every control that shows data has one (fixed captions are exempt). In WinForms the `AutomationId` is the control's `Name`. Name it `<Purpose><ControlType>` in PascalCase English — `SearchButton`, not `Button1` — static, not built from data or an index, and unique within its window. Rows in a grid or a list have no id of their own; find the grid by id and a row by its content. Full rules and the unit test that enforces them: [ADR 0006](../../../docs/adr/0006-front-desk-automationid-conventions.md), `tests/FrontDesk.UnitTests/AutomationIdRuleChecker.cs`.

If the control the Scenario needs has no id yet, add one to the app's own source, following these rules, in the same ticket — never work around a missing id from the test side.

## 3. Write or extend the page object

One class per window (`FrontDeskWindow` for `FrontDeskForm`). It is the only place that holds that window's `AutomationId` values and calls FlaUI; it offers what a user can do and see, in the user's terms (`SearchFor("Anna")`, not `FindFirstDescendant(...)`). Every method that returns or waits for a result goes through `ClickTestWait` (`tests/FrontDesk.ClickTests/Shared/ClickTestWait.cs`) — never add a wait anywhere else. Act through UI Automation patterns first (`AsButton().Invoke()`, `AsTextBox().Text = ...`); fall back to simulated mouse or keyboard input only when no pattern exists or the Scenario is specifically about the input itself.

**Selecting a row in a grid by content:** a row has no `AutomationId` of its own, so find it by its content (`row.Cells[0].Value == name`, the same way `HasResult` already reads a row), then act on that row's own `AutomationElement` through `.Patterns.Invoke.PatternOrDefault?.Invoke()` — not `.Click()`/`.DoubleClick()`, which simulate a real mouse click at screen coordinates and inherit the same foreground-window fragility ADR 0009 found for `SetForegroundWindow`. The Invoke pattern reaches the cell directly, works whether or not the app's window is on top, and both selects the row and moves `DataGridView.CurrentCell` to it — see `FrontDeskWindow.SelectMember` for the worked example.

## 4. Write the test

Extend `FrontDeskClickTests` (or add a new `[TestFixture][Category("Spec-<n>")]` class alongside it for a different window), with `FrontDeskClickTestBase` (a `ClickTestBase<FrontDeskWindow>`) as its base class. One `[Test]` per Scenario:

- Method name starts with the Scenario id: `AS_7_A_freeze_that_covers_today_shows_as_frozen` for `AS-7`.
- Body in three parts, marked `// Given`, `// When`, `// Then`, following the Scenario's Given/When/Then lines — no `AutomationId`, no FlaUI call, no wait in the test itself; call the page object instead.
- `[CancelAfter(120_000)]` (2 minutes), the same as every other Click test.

CI matches a test to its Scenario on the category and the id prefix alone, so get both right.

## 5. Run it, and read a failure

```
./clicktest run --target local                       # on a Windows machine, your own checkout
./clicktest run                                       # from a Mac/PC, with CLICKTEST_TARGET set
```

Every test leaves a screenshot in the Evidence, win or lose; a failing one also leaves a UI tree dump. Read both before changing the test or the app. If `clicktest run` reports the Target is not ready, it names `clicktest restore` as the next command — run that yourself as an explicit step. Never pass `--force` to it, and never run it just because a run failed; it is for a disconnected Desktop session, not for a failing test.

A test that fails once is red, in both loops, with no retry — see `docs/flaky-click-test-policy.md` if a wait needs a longer, named limit.

## Done

The ticket is not done until every Scenario on its `Covers:` line has a passing Click test, run with `clicktest run` against a real Target.
