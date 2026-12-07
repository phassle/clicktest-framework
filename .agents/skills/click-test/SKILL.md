---
name: click-test
description: "Write and run the Click test for a Scenario, against the real running app: explore it first, find or add AutomationIds, follow the page object pattern. Use after a ticket's unit tests are green and its Covers: line names a Scenario, or whenever a Click test needs writing or running."
metadata:
  version: 0.6.0
---

# Click test

One ordinary NUnit test per Scenario, driving the app's real UI through FlaUI. `AGENTS.md`'s standing rule is what sends you here: unit tests first with TDD, then this skill, for every Scenario on the ticket's `Covers:` line.

**Where things are.** `clicktest.config` names the Click test project (`CLICKTEST_PROJECT`). In its folder: `Shared/` (the base class, the waits and the Evidence; never edit it), one subclass of `ClickTestBase<TPage>` with the app's start state, one page object per window, and the test classes. Read the existing page object and tests before writing a new one of either.

## 1. Explore the running app first

Never guess an `AutomationId` or a control's behaviour from the source alone. Start the app with the Scenario's own start state and look at it with `./clicktest explore`, from the repo root. `start` takes `--target <local|ssh://user@host[:port]>`, falling back to `CLICKTEST_TARGET`; the other actions act on the app `start` started.

1. `./clicktest explore start [-- <app arguments...>]` starts the app with the Scenario's "Given" state. With nothing after `--`, the app gets `CLICKTEST_APP_ARGS` from `clicktest.config`. For another start state pass the app's own arguments after `--`, as they are. It builds `CLICKTEST_SOLUTION` first, so the Click test project must build. Over ssh:// it sends your working tree, uncommitted changes included. `./clicktest explore stop` ends it; always stop what you start.
   - An app that writes to a file gets `copy:<repo-relative path>` in place of the path: `start` replaces it with the path of a copy made for the session (it prints `Copy: <path>`), and `stop` removes the copy. The checked-in file is never changed.
2. `./clicktest explore tree [--out <path>]` dumps the UI Automation tree (control type, name, `AutomationId`, enabled state, bounds) and prints it. The `AutomationId` values a page object needs come from here.
3. `./clicktest explore screenshot [--out <path>]` brings back a screenshot of the app window, so you can see what the tree describes. Read the image after fetching it.
4. `./clicktest explore act --id <AutomationId> --action click|type|read [--text <value>]` tries one interaction before you write it into a test: type into a box, click a button, read a label or a value. `--text ''` clears a field.

Do this live, against a real Target. Explore takes no lock: keep sessions short, and if a screenshot shows another app's window, another agent is using the Target; try again. A `Label` with empty text does not appear in the tree and cannot be found by `act`: if a Scenario's control is missing, check whether its text is empty right now before concluding the id is missing.

## 2. Find or add the `AutomationId`

Every window, every control a user acts on, and every control that shows data has one (fixed captions are exempt). In WinForms the `AutomationId` is the control's `Name`. Name it `<Purpose><ControlType>` in PascalCase English (`SearchButton`, not `Button1`), static, not built from data or an index, and unique within its window. Rows in a grid or a list have no id of their own; find the grid by id and a row by its content.

If the control the Scenario needs has no id yet, add one to the app's own source, following these rules, in the same ticket. Never work around a missing id from the test side.

## 3. Write or extend the page object

One class per window. It is the only place that holds that window's `AutomationId` values and calls FlaUI; it offers what a user can do and see, in the user's terms (`SearchFor("Anna")`, not `FindFirstDescendant(...)`). Every method that returns or waits for a result goes through `ClickTestWait` (`Shared/ClickTestWait.cs`); never add a wait anywhere else. Act through UI Automation patterns first (`AsButton().Invoke()`, `AsTextBox().Text = ...`); fall back to simulated mouse or keyboard input only when no pattern exists or the Scenario is specifically about the input itself.

**Selecting a row in a grid by content:** find the row by its content (a cell's value), then act on that row's own `AutomationElement` through `.Patterns.Invoke.PatternOrDefault?.Invoke()`, not `.Click()` or `.DoubleClick()`, which click at screen coordinates and fail when another window is on top. The Invoke pattern reaches the cell directly and selects the row.

## 4. Write the test

Add a `[Test]` to the test class for the Spec, or a new class for another window, with the app's subclass of `ClickTestBase<TPage>` as its base class. One `[Test]` per Scenario:

- The class carries `[Category("Spec-<n>")]` on its own line, `<n>` the Spec's issue number; `[Test]` stands on its own line before each `public void` method.
- The method name starts with the Scenario id: `AS_7_A_freeze_that_covers_today_shows_as_frozen` for `AS-7`.
- The body has three parts, marked `// Given`, `// When`, `// Then`, following the Scenario's lines: no `AutomationId`, no FlaUI call and no wait in the test itself; call the page object instead.
- `[CancelAfter(120_000)]` (2 minutes) on every Click test.

The pull request comment matches a test to its Scenario on the category and the id prefix alone, read from the source file, so get both right and keep that shape.

## 5. Run it, and read a failure

```
./clicktest run --target local --spec <n>            # on a Windows machine, your own checkout
./clicktest run --spec <n>                            # from a Mac/PC, with CLICKTEST_TARGET set
```

`<n>` is the Spec's issue number, the one in `[Category("Spec-<n>")]`. With it, the run writes `evidence/<run-id>/evidence.html`: each Scenario of the Spec with its result and screenshot. The line above the last one names it, or says why there is none. Every test leaves a screenshot in the Evidence, win or lose; a failing one also leaves a UI tree dump. Read both before changing the test or the app. If `clicktest run` reports the Target is not ready, it names `clicktest restore` as the next command: run that yourself as an explicit step. Never pass `--force` to it, and never run it just because a run failed; it is for a disconnected Desktop session, not for a failing test.

A test that fails once is red, in both loops, with no retry. If a wait needs a longer limit, give it a named one in `ClickTestWait`'s style; never a sleep.

## Done

The ticket is not done until every Scenario on its `Covers:` line has a passing Click test, run with `clicktest run --spec <n>` against a real Target, and you have opened that run's `evidence.html` and looked at each Scenario's screenshot. A green test whose screenshot shows the wrong window (another app, a setup screen) is not done. Without a page, open the screenshots in `evidence/<run-id>/` one by one.
