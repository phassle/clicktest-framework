# Flaky click test policy

How a Click test waits, and why a test that fails once stays red. The decision and its reasons are [ADR 0004](adr/0004-flaky-click-test-policy.md).

## No sleeps

A Click test never calls `Thread.Sleep`. Every wait is a condition polled through one shared helper, `ClickTestWait` (`tests/FrontDesk.ClickTests/Shared/ClickTestWait.cs`), built on FlaUI's `Retry`.

| Wait | Limit | Polled every |
|---|---|---|
| An element to appear, or a value to change | 5 seconds | 100 ms |
| The app's main window after start | 30 seconds | 100 ms |
| One Click test, start to finish | 2 minutes | — (`[CancelAfter]`) |
| The whole run (`clicktest run`'s own `--timeout`) | 10 minutes by default | — |

A test may pass a longer limit for one named slow operation. It may not raise the default.

## No retries

A Click test that fails once is red, in both loops. NUnit's retry attribute is not used, and `clicktest run` never re-runs a failed test on its own.

Why: a retry doubles the time a real failure takes to show up, and teaches whoever reads the result that red can be waited out. A test that fails now and then has a real cause, which belongs in the wait or in the app, not in a second attempt.

## On failure, the test says why

A wait that runs out names the `AutomationId` it waited for and the limit it hit (see `ClickTestWait.ForElement`/`ForCondition`), so the failure message alone says what was missing, without reading the Evidence first.

Every Click test leaves, beside its screenshot:

- A screenshot of the app at the end of the test, pass or fail.
- On failure only, a dump of the UI Automation tree (control type, name, `AutomationId`, enabled state, bounds), written by `ClickTestBase.DumpUiTreeOnFailure`.

This is the Evidence `clicktest run` reports ([docs/run-command.md](run-command.md)), and it is what a reviewer sees linked from the pull request check.

## Shown with a deliberate bug

A bug put in on purpose turned both loops red on the first attempt, with no retry hiding it: the wait ran out after 5 seconds and named what it waited for, the screenshot showed the wrong text, and the UI tree dump named the control. `clicktest run` exited 1 in both loops, with the same Evidence. The pull request and workflow run are in [ADR 0004](adr/0004-flaky-click-test-policy.md).
