# Adopting this for your own app

For a team that wants an agent to run real Click tests against its own Windows desktop app, in both an Inner loop and an Outer loop. This guide says what you take from this repo, what you change, what you must decide, and what it costs to keep.

**Taking it is one command.** From a clone of this repo, `bash tools/install.sh <your-repo> --app-project <your app's .csproj>` copies everything in sections 2 to 5 into your repo, with your app's names filled in, and prints what you must fill in yourself; running it again updates the framework and leaves your own files alone. The list of what it copies is [`tools/install-manifest.txt`](../tools/install-manifest.txt). The commands, step by step, are in the [tutorial](tutorial.md): set up a Target with one of its ways (Parts 1 to 6), then follow [Part 7, your own app in your own repo](tutorial.md#part-7-your-own-app-in-your-own-repo). The [`setup-clicktest`](../.agents/skills/setup-clicktest/SKILL.md) skill walks an agent and a person through both.

**Shown:** a small WinForms app in an empty repo of its own, installed this way, green in the Inner loop over SSH against the Azure Target and in the Outer loop on a pull request, with the Scenario comment. Not shown: such an app on a developer's own Windows desktop with `--target local`, and the installer under Git Bash on Windows.

```mermaid
flowchart LR
    T["1. A Target<br/>a Windows desktop"] --> R["2. The Run command<br/>clicktest + clicktest.config"]
    R --> C["3. The Click tests<br/>one per Scenario"]
    C --> O["4. The Outer loop<br/>every pull request"]
    C --> A["5. The agent<br/>skills and the standing rule"]
    O --> W["6. The whole chain<br/>Spec to merged pull request"]
    A --> W
```

## 1. A Target

**What you take.** Nothing, if the Click tests run on a developer's own Windows machine (`--target local`). For a shared machine in Azure, all of `infra/azure/`: `create-vm.sh` creates the machine, `bootstrap.ps1` makes it a Target (OpenSSH, .NET and git, auto-logon, no lock screen, no sleep, the "Disconnect to console" shortcut), `start-vm.sh` starts it, `set-resolution.sh` sets its screen size. None of it names the example app.

**What you change.** `infra/azure/servers.txt` lists your machines. Not on Azure: the Target is any Windows machine with a Desktop session, an SSH address, .NET and git ([GLOSSARY.md](../GLOSSARY.md), "Target"); only the scripts that make one are Azure-specific.

**How to check it.** `./clicktest check --target <local|ssh://user@host>` prints `Target is ready.` or the reasons it is not.

## 2. The Run command

**What you take.** `clicktest` and all of `lib/clicktest/`, unchanged, and `clicktest.config`, which the installer fills in from your app's project. The engine is PowerShell (`lib/clicktest/win/`) and runs on the Windows machine where the tests run; `clicktest` is a thin bash client that sends the commit there over SSH when the Target is `ssh://`. Why one engine: [ADR 0015](adr/0015-one-powershell-engine.md). Options, exit codes, the queue and the Evidence layout: [docs/run-command.md](run-command.md).

**What you change.** In `clicktest.config`, only the app's start arguments for `clicktest explore`, if it takes any; the installer writes the solution to build, the Click test project, the test filter and the built `.exe` ([tutorial 7.1](tutorial.md#71-run-the-installer)).

**What you get without asking.** One lock per machine, so several agents (or an agent and a person) take turns at its one desktop, in both modes. A waiting run names the holder every 30 seconds and gives up with exit 6 after `--wait` minutes; a lock left by a dead run is taken over. Ctrl-C on an `ssh://` run stops it on the Target. `clicktest restore` reboots a Target whose Desktop session broke, and waits until it is ready again.

**Exploring your app.** Set its start arguments for `clicktest explore start` in `CLICKTEST_APP_ARGS` in `clicktest.config`. See [the Run command](run-command.md).

## 3. The Click tests

**What you take.** The folder `Shared/` unchanged, which the installer puts in a new `tests/<App>.ClickTests/` project: `ClickTestBase.cs`, `ClickTestEvidence.cs` and `ClickTestWait.cs` name no app. The pattern: one page object per window, the only place that knows its `AutomationId`s; a test body in Given, When and Then with no id, no FlaUI call and no wait; no sleeps and no retries ([docs/flaky-click-test-policy.md](flaky-click-test-policy.md)).

**What you change.** Nothing in `Shared/`. The installer writes one subclass of `ClickTestBase<TPage>` with the built `.exe` and the page object filled in; you add the app's start state and start arguments if it needs them, as the example app's `FrontDeskClickTestBase.cs` does. The page objects and tests are your own. What to fill in: [tutorial 7.4](tutorial.md#74-fill-in-the-click-test-project).

**The naming rule.** A Click test's class carries the category `Spec-<n>` and its method name starts with the Scenario id (`AS_1_...` for `AS-1`). The pull request comment matches on both, read from the source file, because a TRX report carries no category.

**Worth taking too.** The `AutomationId` convention ([ADR 0006](adr/0006-front-desk-automationid-conventions.md)): the control's `Name`, `<Purpose><ControlType>` in PascalCase, static and unique in its window, grid rows found by content. And the unit test that checks every control of a WinForms form has one: `tests/FrontDesk.UnitTests/AutomationIdRuleChecker.cs`.

## 4. The Outer loop

**What you take.** `.github/workflows/click-test.yml`, the same file this repo runs: `./clicktest run --target local` on GitHub's hosted Windows runner, the Evidence uploaded, the evidence page and the per-Scenario comment. It reads the Click test folder from `clicktest.config`, so it names no app. With it, `src/PrComment/`, `src/PrComment.Core/` (plain `net10.0`) and `.github/workflows/evidence-branch-cleanup.yml`.

**What you change.** Nothing. The workflow reads the .NET SDKs your projects need from their `.csproj` files (`lib/clicktest/dotnet-sdks.sh`), so an app on another SDK than `PrComment`'s .NET 10 needs no edit. Another runner image is its `runs-on`. A workflow you edit is yours: the next install keeps it ([tutorial 7.6](tutorial.md#76-the-outer-loop)).

**What a reviewer sees.** One comment per pull request with each Scenario of the Spec, its result and its screenshot, and `evidence.html` in the artifact. A pull request that mentions no Spec gets a plain "no Spec" comment and stays green.

## 5. The agent

**What you take.** The [`click-test`](../.agents/skills/click-test/SKILL.md) skill: explore the running app with `./clicktest explore`, find or add the `AutomationId`, write the page object and the test, run it. The [`setup-clicktest`](../.agents/skills/setup-clicktest/SKILL.md) skill, if people will set this up with an agent. The standing rule in `AGENTS.md`: unit tests first with TDD, then one Click test per Scenario on the ticket's `Covers:` line.

**What you change.** Nothing: the skills name no app, and find your Click test project through `clicktest.config`. The installer adds the standing rule to a new `AGENTS.md`, or asks you to add it to yours.

**What was decided for you.** No MCP server: an agent built one feature from the Scenario text and the explore commands alone, and found no gap ([ADR 0010](adr/0010-mcp-server-verdict-and-subscription-status-build.md)).

## 6. The whole chain

Take one feature from a Spec to a merged pull request: the Spec's Scenarios in a fenced `gherkin` block ([tutorial 7.2](tutorial.md#72-the-first-spec-and-scenario)), tickets that each name the Scenarios they cover, an agent that builds each ticket with TDD and its Click tests, the Inner loop green, then the Outer loop green with the comment. Then break something on purpose and check that both loops turn red with Evidence that shows why: the proof that green means what it says.

The `spec-to-scenarios` skill turns a Spec's acceptance criteria into Scenarios with stable ids ([ADR 0002](adr/0002-how-a-spec-gets-its-gherkin.md)). It is still worded for a web project; see [known limitations](known-limitations.md#the-two-loops).

## What you must decide

| Decision | Choices | Where it matters |
|---|---|---|
| Where the Inner loop runs | each developer's own Windows machine; a shared Target over SSH; the agent on the Target | [tutorial, "How it fits together"](tutorial.md#how-it-fits-together) |
| The Windows edition of a Target | Windows Server with Desktop Experience (no client licence) by default; Windows 11 only with a confirmed per-user licence | [tutorial 3.3](tutorial.md#33-azure-login-and-the-windows-licence), `docs/research/windows-licence.md` |
| The app's start state for a test | a copied fixture file, a test database, a clean settings folder, a fixed date | [tutorial 7.4](tutorial.md#74-fill-in-the-click-test-project) |
| A sign-in | a test account, or only the sign-in dialog is testable | [tutorial 8.3](tutorial.md#83-look-at-the-app-before-writing-a-scenario) |
| What a pull request shows | the evidence page and the comment, as installed; or only the Evidence artifact, by removing the `evidence-branch` and `comment` jobs | [tutorial 7.6](tutorial.md#76-the-outer-loop) |
| The runner image | a named image such as `windows-2025`, never `-latest`, so a move is its own pull request | [ADR 0001](adr/0001-test-tool-and-hosted-runner.md) |

## What it costs to keep

- **A Target in Azure costs money while it runs.** `Standard_D4s_v5`; it stops itself at 18:00 UTC and a stopped machine costs only its disk. Its Tailscale key must not expire ([tutorial 3.6](tutorial.md#36-stop-tailscale-from-logging-the-target-out)).
- **The two loops run on different Windows versions** (Windows 11 or Server on the Target, Windows Server 2025 on the runner). Re-measure that your app behaves the same in both; a test can be green in one and red in the other.
- **A move to a new runner image is a pull request of its own**, with the Click tests as the check.
- **.NET 10 is supported until November 2028.** The example app, the shared test files and `PrComment` target it. Move them to the next long-term release before then.
- **Package versions:** FlaUI, NUnit and the test SDK are pinned in the Click test project; update them on purpose, with a Click test run.
- **Updates come by running the installer again** ([tutorial 7.7](tutorial.md#77-update-the-framework)). It replaces framework files you have not edited and lists what changed since the commit recorded in `.clicktest-installed`; a framework file you edited stays yours, and gets no fixes until you merge them by hand or pass `--force`.
- **Every `AutomationId` is part of the contract** between the app and its Click tests. Renaming one breaks a test; the unit test in section 3 catches a missing one.
- **What is still unproven** is listed in [docs/known-limitations.md](known-limitations.md). Read it before you rely on a part.

## Every choice, and its record

| Choice | What was chosen | Record |
|---|---|---|
| The test tool and the binding | FlaUI's UIA3 library under NUnit. A Click test carries the category `Spec-<n>` and a method name starting with the Scenario id. | [ADR 0001](adr/0001-test-tool-and-hosted-runner.md), [ADR 0008](adr/0008-pr-comment-per-scenario.md) |
| The .NET version | .NET 10. The Outer loop installs one SDK per version your `.csproj` files target, so an app on another SDK edits no workflow. | [ADR 0016](adr/0016-dotnet-10-and-sdks-from-the-projects.md) |
| Both loops' environments | Outer loop: GitHub's hosted runner, pinned to `windows-2025`. Inner loop: a Windows desktop, your own or a Target over SSH. | [ADR 0001](adr/0001-test-tool-and-hosted-runner.md), [ADR 0003](adr/0003-run-over-ssh.md) |
| The Run command | One PowerShell engine on the Windows machine; a thin bash client; `local` or `ssh://user@host[:port]`. | [ADR 0015](adr/0015-one-powershell-engine.md), [docs/run-command.md](run-command.md) |
| Several agents on one machine | One lock per machine, also in `local` mode; a waiting run names the holder; a stale lock is taken over; each run has its own folder. | [ADR 0007](adr/0007-queue-lock-and-isolation.md), [ADR 0015](adr/0015-one-powershell-engine.md) |
| Waits and retries | Polled waits with named limits; no sleeps; no retries. | [ADR 0004](adr/0004-flaky-click-test-policy.md) |
| The `AutomationId` conventions | The control's `Name`; `<Purpose><ControlType>`; static and unique in its window; rows found by content. | [ADR 0006](adr/0006-front-desk-automationid-conventions.md) |
| The skills, and no MCP server | The `click-test` skill and `clicktest explore`. | [ADR 0009](adr/0009-click-test-pattern-and-explore-scripts.md), [ADR 0010](adr/0010-mcp-server-verdict-and-subscription-status-build.md) |
| The agent on the Target | Claude Code in an SSH session on the Target, testing through `ssh://agent@localhost`. | [ADR 0013](adr/0013-agent-on-the-target-over-ssh.md) |
| What a reviewer sees | The evidence page in the artifact; screenshots in the comment from a branch per pull request. | [ADR 0014](adr/0014-evidence-page-and-evidence-branch.md) |

## Open follow-ups

| Issue | What it tracks |
|---|---|
| [#15](https://github.com/phassle/App-QA-POC/issues/15) | Starting the app and its backend with Aspire |
| [#16](https://github.com/phassle/App-QA-POC/issues/16) | A recorder and review for Click tests, and video |
| [#17](https://github.com/phassle/App-QA-POC/issues/17) | One Windows machine per agent, instead of a queue |
| [#18](https://github.com/phassle/App-QA-POC/issues/18) | How well real apps expose UI Automation |
| [#62](https://github.com/phassle/App-QA-POC/issues/62) | A real seed for the example app's fixture |
| [#68](https://github.com/phassle/App-QA-POC/issues/68) | The Target picks up Specs by itself |
