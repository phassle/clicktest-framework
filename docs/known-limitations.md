# Known limitations

What still holds today. Each item says what is missing or unproven, and where to read more. An item marked **not re-checked after the rewrite** was true of the Run command before it became one PowerShell engine ([ADR 0015](adr/0015-one-powershell-engine.md)) and has not been tried since.

## The two loops

- **The loops run on different Windows versions.** The Inner loop's Target runs Windows 11; the Outer loop's hosted runner runs Windows Server 2025 (`windows-2025`). UI Automation may differ between them, so a Click test can be green in one loop and red in the other. Accepted as a risk in [ADR 0001](adr/0001-test-tool-and-hosted-runner.md).
- **The hosted runner's desktop is 1024x768.** An app under test must fit it. See [ADR 0001](adr/0001-test-tool-and-hosted-runner.md) and `docs/research/hosted-runner-desktop.md`.
- **A job-level or workflow-level `env:` block cannot read the `runner` context** (for example `${{ runner.temp }}`). Only a step's own `env:`, `run:` or `with:` can. GitHub then fails the whole run with "likely failed because of a workflow file issue"; `gh workflow run` shows the real parser error.

## The Target

- **Some checks of the Azure scripts were never run live:** `create-vm.sh` refusing an SSH source that means the whole internet (unit-tested in `tests/azure/`), and the Readiness check failing on a precondition broken on purpose (such as a missing git). Not re-checked after the rewrite.
- **`infra/azure/set-resolution.sh` has only been shown with a size the display accepts.** What it reports when Windows refuses a size has not been tried.

## The Run command

- **`--target local` on a Windows 11 desktop is shown on one machine only**, the Azure Target, which already had every tool. Shown on 7 December 2026: Git Bash started in its Desktop session (session 1, where the engine runs the test step itself, with no scheduled task), the setup doctor, `check` and `run` all exited 0, with 12 of 12 Click tests passed in 55 seconds. Git Bash was started there by a one-off scheduled task, not by a person at the keyboard. Not shown: a newly installed machine, Windows 10, and Windows Home, which has no `quser` ([tutorial, Way A](tutorial.md#part-1-way-a-your-own-windows-machine)).
- **`--target local` from an SSH shell on the Target is shown, with one caveat.** Shown on 7 December 2026: from Git Bash in the Target's SSH shell (session 0), `check` and `run` exited 0 with 12 of 12 Click tests passed, and the test step ran in the Desktop session through a `clicktest-<run-id>` scheduled task. An uncommitted change that broke one Click test was tested without a push (exit 1, its UI tree dump in the Evidence). The caveat: the run id and the `Run ...` line name the last commit even when the working tree is dirty, so such Evidence does not belong to that commit. Use `ssh://agent@localhost` when the Evidence must belong to a pushed commit. See [ADR 0013](adr/0013-agent-on-the-target-over-ssh.md).
- **A test-step timeout has been shown live only through the scheduled task.** When the test step runs directly (on the hosted runner or your own desktop), the timeout is unit-tested only.
- **A caller that dies without running its exit trap leaves the lock behind** (a client killed with SIGKILL, or a network drop). The next run takes the lock over once it is stale: its timeout plus two minutes. Ctrl-C does not have this problem.
- **`clicktest restore` is shown on a disconnected Desktop session made with `tsdiscon`**, not by closing a Remote Desktop window. Shown on 7 December 2026: `check` and `run` exited 3 and named `clicktest restore`; `restore` rebooted the Target, reported it ready after 51 seconds (61 seconds for the whole command) and exited 0, with the resolution unchanged. Also shown: with a Windows setup screen open and the session active, `restore` exited 3 in under 4 seconds without a reboot. Unit-tested only: a disconnected session together with a reason a reboot cannot fix (restore reboots, then reports what is left), and the refusal while another run holds the lock.
- **The setup screen item of the Readiness check is shown with a stand-in screen**, not with the first-logon privacy screen itself. Shown on 7 December 2026: `ms-cxh:localonly`, started in the Desktop session by a one-off scheduled task, opens a Windows setup window in the same host, `WWAHost.exe -ServerName:App.wwa`. From the SSH shell (session 0), `check` and `run` then exited 3 and named it in session 1. With the window closed, `check` exited 0. The check knows only this host. Another kind of setup or system window on top of the desktop still passes it.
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
- **No video.** The screenshot at the end of every Click test and the UI tree dump on failure are the Evidence. Video belongs with [#16](https://github.com/phassle/clicktest-framework/issues/16), which is parked.

## The example app and the tools

- **The example app's fixture database is a hand-built mock**, and it stays one: it covers what the Click tests need. See `fixtures/front-desk/NOTE.md` and [ADR 0005](adr/0005-front-desk-data-source-and-ui-framework.md).
- **The route for your own app has been shown on one small app only:** a WinForms app in an empty repo, installed with `tools/install.sh` ([tutorial Part 7](tutorial.md#part-7-your-own-app-in-your-own-repo)), green in the Inner loop from a Mac against the Azure Target and in the Outer loop on the hosted runner. Its update route was shown too, with the app on .NET 8 beside `PrComment` on .NET 10 in the Outer loop ([ADR 0016](adr/0016-dotnet-10-and-sdks-from-the-projects.md)). Not shown: that route with `--target local` on a developer's own Windows desktop, and an app with more than one window.
- **`tools/install.sh` has been run on macOS only.** Under Git Bash on Windows it is untested; there `ln -s` may copy the skill folder instead of linking it, and the copy is not updated by a later install.
- **An update does not remove a framework file that is no longer part of the framework.** It replaces and adds files; one dropped from the manifest stays in the other repo until removed by hand.
- **The setup doctor's Windows branch** (`.agents/skills/setup-clicktest/scripts/doctor.sh` under Git Bash) has been run on one Windows 11 machine, the Azure Target, where every tool but `az` was found. Its answers for a missing tool on Windows are covered by unit tests with fakes only.
