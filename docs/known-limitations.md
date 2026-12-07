# Known limitations

What still holds today. Each item says what is missing or unproven, and where to read more. An item marked **not re-checked after the rewrite** was true of the Run command before it became one PowerShell engine ([ADR 0015](adr/0015-one-powershell-engine.md)) and has not been tried since.

## The two loops

- **The loops run on different Windows versions.** The Inner loop's Target runs Windows 11; the Outer loop's hosted runner runs Windows Server 2025 (`windows-2025`). UI Automation may differ between them, so a Click test can be green in one loop and red in the other. Accepted as a risk in [ADR 0001](adr/0001-test-tool-and-hosted-runner.md).
- **The hosted runner's desktop is 1024x768.** An app under test must fit it. See [ADR 0001](adr/0001-test-tool-and-hosted-runner.md) and `docs/research/hosted-runner-desktop.md`.
- **A job-level or workflow-level `env:` block cannot read the `runner` context** (for example `${{ runner.temp }}`). Only a step's own `env:`, `run:` or `with:` can. GitHub then fails the whole run with "likely failed because of a workflow file issue"; `gh workflow run` shows the real parser error.
- **The `spec-to-scenarios` skill is still worded for a web project.** Its Environment step asks for a Playwright configuration and a `webServer` command, and its handover request addresses a Playwright planner. For a desktop Spec, put the Readiness check, the app's start arguments and the `click-test` skill in their place by hand. See [ADR 0002](adr/0002-how-a-spec-gets-its-gherkin.md) and the proposed fix, [docs/proposals/spec-to-scenarios-desktop.md](proposals/spec-to-scenarios-desktop.md).

## The Target

- **Some checks of the Azure scripts were never run live:** `create-vm.sh` refusing an SSH source that means the whole internet (unit-tested in `tests/azure/`), and the Readiness check failing on a precondition broken on purpose (such as a missing git). Not re-checked after the rewrite.
- **`infra/azure/set-resolution.sh` has only been shown with a size the display accepts.** What it reports when Windows refuses a size has not been tried.
- **A disconnected Desktop session has not been shown on the PowerShell engine.** `check` and `run` should exit 3 and name `clicktest restore`; this is unit-tested. Not re-checked after the rewrite.

## The Run command

- **`--target local` on a Windows desktop has been shown only on the hosted runner.** Running it from Git Bash on your own Windows machine (Way A in the [tutorial](tutorial.md)) has not been shown on the PowerShell engine.
- **`--target local` from an SSH shell on the Target is shown, with one caveat.** Shown on 7 December 2026: from Git Bash in the Target's SSH shell (session 0), `check` and `run` exited 0 with 12 of 12 Click tests passed, and the test step ran in the Desktop session through a `clicktest-<run-id>` scheduled task. An uncommitted change that broke one Click test was tested without a push (exit 1, its UI tree dump in the Evidence). The caveat: the run id and the `Run ...` line name the last commit even when the working tree is dirty, so such Evidence does not belong to that commit. Use `ssh://agent@localhost` when the Evidence must belong to a pushed commit. See [ADR 0013](adr/0013-agent-on-the-target-over-ssh.md).
- **A test-step timeout has been shown live only through the scheduled task.** When the test step runs directly (on the hosted runner or your own desktop), the timeout is unit-tested only.
- **A caller that dies without running its exit trap leaves the lock behind** (a client killed with SIGKILL, or a network drop). The next run takes the lock over once it is stale: its timeout plus two minutes. Ctrl-C does not have this problem.
- **`clicktest restore`'s reboot has been shown by calling its reboot-and-wait step directly**, on a Target that was ready. The engine's "needs a reboot" answer, and the refusal while another run holds the lock, are unit-tested only.
- **Run folders older than 24 hours are removed at the start of each run.** This is unit-tested; a real day-old folder has not been seen removed.
- **`ssh://` mode always sends the commit with `git archive`.** Fetching it on the Target with SSH agent forwarding was never tried. See [ADR 0003](adr/0003-run-over-ssh.md).

## Explore

- **`clicktest explore` takes no lock.** Two agents exploring the same machine at once, or exploring while a run tests, can disturb each other. It has not been tried with two agents at once.
- **`clicktest explore start` sends the working tree**, uncommitted changes included, unlike `clicktest run --target ssh://...`, which needs a pushed commit. This is on purpose: you explore before there is a commit to push. See [ADR 0009](adr/0009-click-test-pattern-and-explore-scripts.md).
- **`explore` in `local` mode has not been shown on Windows.** It has been shown over `ssh://`.
- **A WinForms `Label` with empty `Text` is invisible to UI Automation's default search**, even by its own `AutomationId`. A page object that must check that a label is empty should wait on the action that empties it, not on the label. See [ADR 0009](adr/0009-click-test-pattern-and-explore-scripts.md).

## The evidence page and the pull request comment

- **A screenshot or UI tree dump can appear twice in the Evidence**, once at the top and once under a `<machine>_<run-id>/In/<guid>/` folder. vstest sometimes moves a test's attachment into its own folder. Nothing is lost.
- **A TRX report carries none of NUnit's `[Category]` information.** The comment reads the category from the Click test source instead, line by line. It expects each `[Category("Spec-<n>")]` on its own line before the class, `[Test]` on its own line before each method, and each test method declared `void`. A file written another way (`[TestFixture, Category("Spec-40")]` on one line, or an `async Task` test) is not matched. See [ADR 0008](adr/0008-pr-comment-per-scenario.md).
- **The comment assumes one Click test project.** `PrComment` takes one `--click-tests-dir`.
- **A pull request from a fork gets no comment and no evidence page.** Its token cannot write, so the steps are skipped.
- **No video.** The screenshot at the end of every Click test and the UI tree dump on failure are the Evidence. Video belongs with [#16](https://github.com/phassle/App-QA-POC/issues/16), which is parked.

## The example app and the tools

- **The example app's fixture database is a hand-built mock**, not a copy of a real system's seed. See `fixtures/front-desk/NOTE.md`, [ADR 0005](adr/0005-front-desk-data-source-and-ui-framework.md) and [#62](https://github.com/phassle/App-QA-POC/issues/62).
- **The example app, the Click tests and `PrComment` target .NET 8**, whose support from Microsoft ended in November 2026. Moving them to a newer long-term release has not been started.
- **The route for your own app has been shown on one small app only:** a WinForms app in an empty repo, installed with `tools/install.sh` ([tutorial Part 7](tutorial.md#part-7-your-own-app-in-your-own-repo)), green in the Inner loop from a Mac against the Azure Target and in the Outer loop on the hosted runner. Not shown: that route with `--target local` on a developer's own Windows desktop, an app that is not .NET 8, and an app with more than one window.
- **`tools/install.sh` has been run on macOS only.** Under Git Bash on Windows it is untested; there `ln -s` may copy the skill folder instead of linking it, and the copy is not updated by a later install.
- **An update does not remove a framework file that is no longer part of the framework.** It replaces and adds files; one dropped from the manifest stays in the other repo until removed by hand.
- **The setup doctor's Windows branch** (`.agents/skills/setup-clicktest/scripts/doctor.sh` under Git Bash) is covered by unit tests with fakes only.
