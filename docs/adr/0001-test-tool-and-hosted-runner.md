# Test tool and hosted runner for Click tests

> **2026-12-07:** the Click tests now target .NET 10 ([ADR 0016](0016-dotnet-10-and-sdks-from-the-projects.md)). FlaUI 5.0 still targets .NET 8, and a .NET 10 project uses it unchanged.

**Context.** The outer loop needs a way to drive a Windows desktop app's real UI from GitHub Actions and get back a screenshot and a pass/fail result.

**Decision.** Click tests are written in C# with FlaUI's UIA3 library, run under NUnit, and the outer loop runs on GitHub's hosted Windows runner pinned to `windows-2025` (not `windows-latest`), decided on [ticket 25](https://github.com/phassle/clicktest-framework/issues/25).

**Why.** FlaUI targets .NET 8 directly, needs no separate server process (just the OS's built-in UI Automation COM interfaces), and is the same C# the app is written in. NUnit runs tests one at a time by default, which Click tests sharing one desktop need.

**Considered options**

- A self-hosted runner: kept as the fallback only, triggered solely by the three-part rule in ticket 25 (the test passes on the Windows 11 Target, fails on the hosted runner for a reason tied to its desktop, and a workflow change does not fix it). Not triggered here; see the measured answers below.
- pywinauto and the Appium successors to WinAppDriver (`appium-wincore-driver`, NovaWindows): see `docs/research/test-tool-candidates.md`. Both add a second language runtime or an extra WebDriver-over-HTTP hop that the in-process, single-language FlaUI stack does not need.

**Measured here (ticket 41, 10 consecutive green runs on `windows-2025-vs2026`, 2026-12-02).**

| Question | Answer |
|---|---|
| Hosted runner's screen resolution | **1024×768.** Measured directly: the screenshot the Click test takes is a full-screen capture, and its own pixel dimensions are 1024×768 on every run checked (confirmed on the first and the tenth green run). This matches the only figure found in research (a 2020-era report for the then-current image family) and is now confirmed for the current `windows-2025-vs2026` image. The app fits well inside it. |
| Failures over 10 consecutive runs | **0 of 10.** Runs [#3](https://github.com/phassle/clicktest-framework/actions/runs/46956871398) through [#12](https://github.com/phassle/clicktest-framework/actions/runs/46959423622) in the workflow's run list were all green back to back. Two earlier runs on this same branch failed first, both before any test executed and both fixed in this ticket (an invalid `${{ runner.temp }}` reference in job-level `env:`, then a false positive in the AutomationId rule checker); neither was a flake, and no failure after that was tied to the runner's desktop. |
| Run time (whole workflow: checkout, .NET setup, restore, build, test, upload) | **68–85 seconds, averaging ~77s**, across the 10 green runs. The Click test itself (app start, find, click, wait, screenshot) finished in under a second each time (NUnit reported 485ms–883ms for the whole test assembly). |
| Does FlaUI's UIA3 report WinForms' `Name` as `AutomationId` for Button and Label? | **Yes**, confirmed directly on the hosted runner: `ConditionFactory.ByAutomationId("ClickMeButton")` and `ByAutomationId("ResultLabel")` both found their control on every run, and the `MainForm_has_no_automation_id_violations` unit test (which also runs on this runner) further confirms both are reported as non-empty, intentional names. No UIA2 fallback was needed. |
| Do the 5s (element) and 30s (main window) wait limits hold? | **Yes, comfortably.** Finding the main window, finding each control and waiting for the label's text to change all completed within the test's total ~0.5–0.9s run time — nowhere near the 5s/30s limits. No wait ever timed out across the 10 runs. |

**Consequences.** FlaUI has no built-in text dump of the UI tree (only the companion GUI tool FlaUInspect, meant for a human authoring tests). The Click test base class (`tests/TrivialApp.ClickTests/Shared/ClickTestBase.cs`) builds its own, walking `AutomationElement.FindAllChildren()` and writing control type, name, AutomationId, enabled state and bounds for every element, on failure only.

**What the build also showed, beyond the map's open points**

- A job-level (or workflow-level) `env:` block cannot read the `runner` context (`${{ runner.temp }}`); only `steps.<id>.env`, `steps.<id>.run` and `steps.<id>.with` can. GitHub rejects the whole run before any job starts, with the unhelpful top-level message "This run likely failed because of a workflow file issue" — `gh workflow run` (`workflow_dispatch`) surfaces the real parser error ("Unrecognized named-value: 'runner'") where a `push`-triggered run does not. Worth remembering for the next workflow in this repo.
- The AutomationId rule checker's own "designer default" heuristic (typeName + optional digits) must not be applied to a window's own class-matching name: ticket 31's own example AutomationId for a window is `FrontDeskForm`, which *is* the class name, so the checker now only requires a window's `Name` to be non-empty, not "not equal to its own type name".
