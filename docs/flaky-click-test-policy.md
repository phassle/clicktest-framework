# Flaky click test policy

How a Click test waits, and why a test that fails once stays red. Decided in [ticket #30](https://github.com/phassle/App-QA-POC/issues/30); the policy is recorded as [ADR 0004](adr/0004-flaky-click-test-policy.md), with what [ticket #45](https://github.com/phassle/App-QA-POC/issues/45)'s deliberate bug showed about it in practice.

## No sleeps

A Click test never calls `Thread.Sleep`. Every wait is a condition polled through one shared helper, `ClickTestWait` (`tests/TrivialApp.ClickTests/Shared/ClickTestWait.cs`), built on FlaUI's `Retry`.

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

This is the Evidence `clicktest run` reports (`docs/run-command.md`), and it is what a reviewer sees linked from the pull request check.

## What the deliberate bug confirmed (ticket #45)

Breaking the trivial app on purpose (the button's click handler no longer updates the label) produced exactly the policy's intended failure shape, in both loops, from the same test files and the same `clicktest run` command:

- The test failed on its **first** attempt, with no retry hiding it: `ClickTestWait.ForCondition`'s own wait for the label text ran out after 5 seconds and threw `TimeoutException`, naming the condition it was waiting for.
- The screenshot showed the stale label text ("Not clicked") after the click, and the UI tree dump (taken because the test failed) listed the label's own `AutomationId`, confirming the control that held the wrong value.
- `clicktest run` exited 1 in both the inner loop (`ssh://`, from the Mac, against the Target) and the outer loop (`local`, on the hosted runner), with the same Evidence shape in each.
- This was the first real Click test failure this repo had ever produced, and it surfaced a real defect in the tree dump itself: one unreadable UIA3 property was blanking the whole dump instead of just itself. Fixed as part of this same ticket (see ADR 0004) — "on failure, the test says why" above describes the dump as it works after that fix.

See [ADR 0004](adr/0004-flaky-click-test-policy.md) for the exact pull request and workflow run this was demonstrated against.
