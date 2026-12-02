# Test tool and hosted runner for Click tests

**Context.** The outer loop needs a way to drive a Windows desktop app's real UI from GitHub Actions and get back a screenshot and a pass/fail result.

**Decision.** Click tests are written in C# with FlaUI's UIA3 library, run under NUnit, and the outer loop runs on GitHub's hosted Windows runner pinned to `windows-2025` (not `windows-latest`), decided on [ticket 25](https://github.com/phassle/App-QA-POC/issues/25).

**Why.** FlaUI targets .NET 8 directly, needs no separate server process (just the OS's built-in UI Automation COM interfaces), and is the same C# the app is written in. NUnit runs tests one at a time by default, which Click tests sharing one desktop need.

**Considered options**

- A self-hosted runner: kept as the fallback only, triggered solely by the three-part rule in ticket 25 (the test passes on the Windows 11 Target, fails on the hosted runner for a reason tied to its desktop, and a workflow change does not fix it). Not triggered here; see the measured answers below.
- pywinauto and the Appium successors to WinAppDriver (`appium-wincore-driver`, NovaWindows): see `research/test-tool-candidates`. Both add a second language runtime or an extra WebDriver-over-HTTP hop that the in-process, single-language FlaUI stack does not need.

**Measured here (ticket 41, 10 consecutive runs on the hosted runner).**

| Question | Answer |
|---|---|
| Hosted runner's screen resolution | _measured once the workflow has run; see the run logs linked from this ticket's report_ |
| Failures over 10 consecutive runs | _measured once 10 runs have completed_ |
| Run time (build + test) | _measured once the workflow has run_ |
| Does FlaUI's UIA3 report WinForms' `Name` as `AutomationId` for Button and Label? | _measured once the workflow has run_ |
| Do the 5s (element) and 30s (main window) wait limits hold? | _measured once the workflow has run_ |

**Consequences.** FlaUI has no built-in text dump of the UI tree (only the companion GUI tool FlaUInspect, meant for a human authoring tests). The Click test base class (`tests/TrivialApp.ClickTests/Shared/ClickTestBase.cs`) builds its own, walking `AutomationElement.FindAllChildren()` and writing control type, name, AutomationId, enabled state and bounds for every element, on failure only.
