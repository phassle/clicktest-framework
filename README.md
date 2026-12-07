# clicktest-framework

A framework that lets an AI coding agent test a Windows desktop app (.exe) for real: start it, click in it, and see what it showed. You take it into your own app's repo with one command ([Take it into your own app](#take-it-into-your-own-app)).

This repo also holds a working demo, built with the framework: an example app that goes from a written requirement to a merged pull request. Along the way the agent verifies its own work against the running app, and a reviewer sees the result per requirement.

> **Status, 7 December 2026:** [Spec #40](https://github.com/phassle/clicktest-framework/issues/40) is done: the front desk app goes from a Spec to a green pull request, with both loops working. The Run command is now one PowerShell engine that runs on the Windows machine where the tests run ([#82](https://github.com/phassle/clicktest-framework/issues/82)), and a setup skill walks a person and an agent from nothing to a green run. See [What works today](#what-works-today). To set it all up yourself, follow [`docs/tutorial.md`](docs/tutorial.md).

## The problem

Teams that maintain Windows desktop apps say AI-assisted coding works poorly for them. The agent can write code, but it cannot run the app, so it cannot see whether the code works. It guesses.

```mermaid
flowchart LR
    A["Agent writes code"] --> B{"Can it run<br/>the Windows app?"}
    B -- "No (today)" --> C["It guesses.<br/>A person tests by hand."]
    B -- "Yes (with this)" --> D["It runs a Click test<br/>and sees the result."]
    D --> E["It fixes its own mistakes<br/>before a person looks."]
```

## The idea in one picture

A requirement is written as a **Scenario**. Each Scenario gets exactly one **Click test**, which drives the app's real window. The same Click tests run in two places: where the agent works (the **Inner loop**) and on every pull request (the **Outer loop**).

```mermaid
flowchart TD
    Spec["Spec<br/>(a GitHub issue)"] --> Scen["Scenarios<br/>Given / When / Then, ids AS-1, AS-2 ..."]
    Scen --> Tick["Tickets<br/>each says which Scenarios it covers"]
    Tick --> Agent["Coding agent<br/>writes the code and one Click test per Scenario"]
    Agent --> Inner["Inner loop<br/>the agent runs the Click tests itself"]
    Inner -- "red: fix and run again" --> Agent
    Inner -- "green" --> PR["Pull request"]
    PR --> Outer["Outer loop<br/>the same Click tests run again"]
    Outer --> Comment["Comment on the pull request<br/>one row per Scenario, with a screenshot"]
    Comment --> Review["A person reviews and merges"]
```

## The words used here

| Word | Meaning |
|---|---|
| **Spec** | The GitHub issue that describes the feature. It holds the Scenarios. |
| **Scenario** | One requirement, written as Given / When / Then, with a stable id such as `AS-1`. |
| **Click test** | A test that starts the app and uses its real window: clicks, types, reads what is shown. |
| **Target** | The Windows machine the Click tests run on. |
| **Desktop session** | A logged-on Windows desktop on the Target. A window needs one to exist. |
| **Run command** | `clicktest run`. The one command that runs the Click tests on a Target. |
| **Readiness check** | `clicktest check`. Says whether a Target can run Click tests right now. |
| **Evidence** | What a run leaves behind: a screenshot per test, a dump of the UI on failure, and the test report. |
| **Inner loop** | The agent running the Click tests while it works. |
| **Outer loop** | The same Click tests running on every pull request. |

The full list is in [GLOSSARY.md](GLOSSARY.md).

## The two loops

Both loops use the same test files and the same Run command. Only the place differs.

```mermaid
flowchart LR
    subgraph inner["Inner loop: while the agent works"]
        direction TB
        Mac["Mac or PC<br/>agent + clicktest run"] -- "SSH" --> Target["Target<br/>Windows 11 machine in Azure"]
        Target --> App1["The app runs in the<br/>Desktop session"]
        App1 -- "Evidence copied back" --> Mac
    end
    subgraph outer["Outer loop: on every pull request"]
        direction TB
        GH["GitHub pull request"] --> Runner["GitHub hosted runner<br/>windows-2025"]
        Runner --> App2["The app runs on the<br/>runner's desktop"]
        App2 -- "Evidence uploaded" --> GH
    end
    inner -. "same Click tests,<br/>same Run command" .- outer
```

| | Inner loop | Outer loop |
|---|---|---|
| Who starts it | The agent, or a developer | GitHub, on every push to a pull request |
| Where the app runs | The Target, reached over SSH | GitHub's hosted Windows runner |
| Command | `clicktest run --target ssh://user@host`, or `--target local` on your own Windows machine | `clicktest run --target local` |
| What is tested | Over SSH: the pushed commit, from a clean working tree. Local: the working tree as it is | The pull request's commit |
| Where the Evidence ends up | `evidence/<run-id>/` in the checkout | A build artifact, linked from the comment |

## What one run does

This is the Inner loop: one `clicktest run` from a Mac against the Target. The Run command's engine is PowerShell and runs on the Target; on the Mac, `clicktest` only sends the commit (the engine is part of it) and copies the Evidence back.

```mermaid
sequenceDiagram
    participant A as Agent on the Mac
    participant C as clicktest run
    participant T as Target (over SSH)
    participant D as Desktop session
    participant App as The app

    A->>C: clicktest run
    C->>C: Stop if the commit is unpushed or the tree is dirty
    C->>T: Send the commit (git archive), start the engine
    T->>T: Build, take the lock, Readiness check
    T->>T: Start the tests through a scheduled task
    T->>D: The task runs in the Desktop session
    D->>App: Start the app
    D->>App: Click, type, read (UI Automation)
    App-->>D: What the window shows
    D-->>T: Screenshot, test report, exit code
    T->>T: Release the lock
    T-->>C: Evidence copied back
    C-->>A: Exit code, then "Evidence: evidence/<run-id>"
```

**Why the scheduled task?** A command sent over SSH runs in a session with no desktop, so it cannot open a window. The scheduled task is the way into the Desktop session, where the app can show its window and be clicked. The engine decides this itself: from an SSH shell it uses the task; on a desktop it is already in (your own Windows machine, GitHub's runner) it runs the tests directly.

### What the exit code and the Evidence tell the agent

The agent must know whether to fix its code or report the machine, so each kind of failure has its own exit code: a failed Click test or a failed build means fix the code; a Target that is not ready or busy means report it, or wait. Every run leaves its Evidence in `evidence/<run-id>/`: the build and test output, the test report, a screenshot per Click test, and a dump of the UI on failure. The run id holds the commit, so the Evidence always belongs to a known commit, and the folder is gitignored. The codes and the layout: [docs/run-command.md](docs/run-command.md).

## From a Scenario to a Click test

One Scenario, one Click test. The binding is a naming rule, so CI can match them without extra tooling.

```mermaid
flowchart LR
    S["Scenario in the Spec<br/><b>AS-1 Search for a member</b><br/>Given the app is open on 2026-01-15<br/>When staff search for 'lind'<br/>Then the results include Anna Lindqvist"]
    T["Click test<br/>category <b>Spec-40</b><br/>method <b>AS_1_Search_for_a_member</b>"]
    P["Page object<br/>one class per window<br/>knows the control ids"]
    W["The app's window<br/>controls found by <b>AutomationId</b>"]
    S -- "matched by category<br/>and id prefix" --> T
    T -- "says what a user does" --> P
    P -- "UI Automation" --> W
```

- The **test body** reads like the Scenario: Given, When, Then. It holds no control ids and no waits.
- The **page object** is the only place that knows the window's `AutomationId` values.
- Tests **wait on conditions** (5 seconds for a control, 30 seconds for the main window). They never sleep and never retry. A test that fails once is red.
- Every test starts its own copy of the app against its own copy of the database, with a fixed date, so it sees the same data every time.

## What the reviewer sees

On each pull request, one comment, **Acceptance Scenarios (BDD) for Spec #&lt;n&gt;**, shows the result per Scenario with its screenshot. It is updated on every push. The same Scenarios, each beside its screenshot, are on one page, `evidence.html`, in the run's Evidence artifact. A pull request linked to no Spec gets a short comment with the Click test totals instead, and no page.

| Scenario | Given / When / Then | Result | Evidence |
|---|---|---|---|
| `AS-1` Search for a member | Given the app is open ... | Passed | screenshot |
| `AS-2` See a member's subscription status | Given the app is open ... | **Failed** | screenshot, UI tree |
| `AS-3` Check in a member | Given the app is open ... | No test | |

A Scenario with no Click test shows as "no test". Two Click tests that claim the same Scenario fail the check.

## Several agents, one Target

A desktop has one mouse and one keyboard focus. Two runs at once would disturb each other, so runs against one Target take turns.

```mermaid
sequenceDiagram
    participant A as Agent A
    participant B as Agent B
    participant T as Target

    A->>T: clicktest run
    T-->>A: Lock taken, tests start
    B->>T: clicktest run
    T-->>B: Busy, held by Agent A. Waiting.
    Note over B: Prints who holds the Target,<br/>every 30 seconds
    T-->>A: Done, lock released
    T-->>B: Lock taken, tests start
    T-->>B: Done
```

Every run takes the lock, also `--target local` on your own machine, so an agent on the Target and one calling it over SSH never collide. Each run has its own folder for its code, build and Evidence, so no agent sees another's work. A run that died stops blocking the Target after a known time, and Ctrl-C on a run over SSH stops it on the Target and releases the lock at once.

## How an agent finds its way in the app

Before it writes a Click test, the agent looks at the running app with `clicktest explore`. Each action does one thing.

```mermaid
flowchart LR
    S1["Start or stop the app<br/>with a chosen database and date"] --> S2["Take a screenshot<br/>of the window"]
    S2 --> S3["Dump the UI tree<br/>type, name, AutomationId, state"]
    S3 --> S4["Try one action<br/>click, type or read by AutomationId"]
    S4 --> W["Write the Click test"]
```

A `click-test` skill holds these steps and the rules above. No MCP server is built.

## The demo app

The app under test is a **front desk app** for check-in, built as WinForms on .NET 10 so it feels like the legacy apps teams maintain. It gets three features, in this order:

1. Search for a member by name. **Built**.
2. See the member's subscription status. **Built**.
3. Check the member in. **Built**.

It reads a checked-in fixture database directly (plain SQL, no ORM; see `fixtures/front-desk/NOTE.md` and [ADR 0005](docs/adr/0005-front-desk-data-source-and-ui-framework.md) for why that fixture is a hand-built mock), and takes `--database <path>` and `--today <YYYY-MM-DD>` so a Click test sees the same data every run.

A **trivial app** stood in before it: one button that changes a label, used to prove the loops work. It has been retired now that the front desk app exists.

## What works today

Last updated 7 December 2026.

| What | State | Record |
|---|---|---|
| The front desk app: search, subscription status, check-in | Built, 12 Click tests, one per Scenario of [Spec #40](https://github.com/phassle/clicktest-framework/issues/40) | [ADR 0005](docs/adr/0005-front-desk-data-source-and-ui-framework.md), [ADR 0011](docs/adr/0011-check-in-and-demo-wrap-up.md) |
| The Inner loop over SSH | Green from a Mac against the Azure Target `vm-appqapoc-01` | [ADR 0003](docs/adr/0003-run-over-ssh.md) |
| The Outer loop | Green on every pull request, on GitHub's `windows-2025` runner, with `--target local` | [ADR 0001](docs/adr/0001-test-tool-and-hosted-runner.md) |
| A deliberate bug turns both loops red | Shown, with screenshots that show why | [ADR 0004](docs/adr/0004-flaky-click-test-policy.md), [ADR 0011](docs/adr/0011-check-in-and-demo-wrap-up.md) |
| The Run command as one PowerShell engine | `check`, `run`, `restore` and `explore` on the Windows machine where the tests run; the caller's bash is a thin client | [#82](https://github.com/phassle/clicktest-framework/issues/82), [ADR 0015](docs/adr/0015-one-powershell-engine.md) |
| Several agents on one machine | One lock per machine, in both modes; a waiting run names the holder; a stale lock is taken over; Ctrl-C releases it | [ADR 0007](docs/adr/0007-queue-lock-and-isolation.md) |
| Restore a broken Desktop session | Reboot the Target and wait until it is ready: 51 seconds on `vm-appqapoc-01` | [docs/run-command.md](docs/run-command.md) |
| The screen size | `infra/azure/set-resolution.sh` sets 1280x1024; it survives a reboot | [infra/azure/README.md](infra/azure/README.md) |
| Pull request comment and evidence page | One row and one screenshot per Scenario; `evidence.html` in the artifact. A pull request that mentions no Spec gets a plain "no Spec" comment and stays green | [ADR 0008](docs/adr/0008-pr-comment-per-scenario.md), [ADR 0014](docs/adr/0014-evidence-page-and-evidence-branch.md) |
| Explore and the `click-test` skill | An agent built a feature from the Scenario text alone, with no MCP server | [ADR 0009](docs/adr/0009-click-test-pattern-and-explore-scripts.md), [ADR 0010](docs/adr/0010-mcp-server-verdict-and-subscription-status-build.md) |
| The coding agent on the Target | Claude Code on the Target ran the Click tests against `ssh://agent@localhost`, 12 of 12 green | [ADR 0013](docs/adr/0013-agent-on-the-target-over-ssh.md) |
| The setup skill | `setup-clicktest` and its read-only doctor walk a person and an agent from nothing to a green run | [the skill](.agents/skills/setup-clicktest/SKILL.md) |
| Another app | `tools/install.sh` takes the framework into another repo in one command. A small WinForms app in an empty repo of its own, installed this way, went green in both loops with the Scenario comment. Also tried on a real WinForms app built on the Target; its code, tests and notes are kept outside this repo | [tutorial, Parts 7 and 8](docs/tutorial.md#part-7-your-own-app-in-your-own-repo) |
| The Target picks up Specs by itself | Parked | [#68](https://github.com/phassle/clicktest-framework/issues/68) |
| Another agent than Claude Code, in a container | Discovery, not started | [#78](https://github.com/phassle/clicktest-framework/issues/78), [#79](https://github.com/phassle/clicktest-framework/issues/79) |

What is not proven yet, or not re-checked since the rewrite: [docs/known-limitations.md](docs/known-limitations.md).

## Try what exists

The full setup, step by step (for a person or an agent), is [`docs/tutorial.md`](docs/tutorial.md): first on your own Windows machine, then with a Target in Azure (from a Mac or a Windows machine), the Outer loop, the agent on the Target, and another app. An agent can walk you through it: the [`setup-clicktest`](.agents/skills/setup-clicktest/SKILL.md) skill.

Check that a Target can run Click tests, your own Windows desktop or one over SSH:

```bash
./clicktest check --target local
./clicktest check --target ssh://<user>@<host>
```

It prints the screen resolution and `Target is ready.`, or the reasons it is not.

Run the script tests (bash, and the engine's PowerShell tests when `pwsh` is installed), and the front desk app's logic unit tests, on a Mac:

```bash
bash tests/run.sh
dotnet test tests/FrontDesk.Core.Tests/FrontDesk.Core.Tests.csproj
```

Run every test, including the Windows-only AutomationId check, on a Windows machine with a desktop:

```bash
dotnet test FrontDesk.sln
```

## Take it into your own app

From a clone of this repo, with your app's repo beside it:

```bash
bash tools/install.sh ../your-repo --app-project src/YourApp/YourApp.csproj
```

It copies the Run command, a Click test project with the shared classes, `clicktest.config`, the Outer loop workflow, the pull request comment and the skills into your repo, and prints what is left to fill in: the Spec, the page object and the tests. Run it again to update; your own files are left alone. The steps: [tutorial, Part 7](docs/tutorial.md#part-7-your-own-app-in-your-own-repo); what you decide and what it costs to keep: [docs/adoption-guide.md](docs/adoption-guide.md).

## Where things are

| Path | What it holds |
|---|---|
| `clicktest` | The Run command: a thin bash client for `check`, `run`, `restore` and `explore` |
| `lib/clicktest/win/` | The engine: PowerShell that runs on the Windows machine where the tests run |
| `clicktest.config` | What the Run command builds and tests: the front desk app in this repo |
| `tools/install.sh` | Takes the framework into another repo; `tools/install-manifest.txt` lists what it copies, `tools/templates/` what it fills in |
| `src/FrontDesk/` | The front desk app (thin WinForms forms) |
| `src/FrontDesk.Core/` | Its logic: the clock, the fixture data reader, member search; a plain `net10.0` project, so `dotnet test` runs on a Mac |
| `src/PrComment/`, `src/PrComment.Core/` | The pull request comment and the evidence page |
| `tests/FrontDesk.Core.Tests/`, `tests/PrComment.Core.Tests/` | Unit tests for that logic (TDD) |
| `tests/FrontDesk.ClickTests/` | The Click tests, the page object and the shared base class, wait helper and Evidence capture |
| `tests/FrontDesk.UnitTests/` | The test that checks every form's controls' `AutomationId` names |
| `tests/clicktest/`, `tests/azure/`, `tests/fixtures/` | Unit tests for the engine (`win_*_test.ps1`), the scripts and the fixture |
| `fixtures/front-desk/` | The checked-in fixture database, its build script, and the note on why it is a mock |
| `.github/workflows/` | The Outer loop (`click-test.yml`, the same file the installer copies), the fast checks, and this repo's Windows-only unit tests |
| `.agents/skills/click-test/` | How an agent explores the app and writes a Click test |
| `.agents/skills/setup-clicktest/` | How an agent sets everything up with a person, and its read-only doctor |
| `infra/azure/` | Scripts that create a Target in Azure, with their own README |
| `docs/tutorial.md` | The whole setup, step by step, with the expected result of each step |
| `docs/run-command.md` | The Run command: options, exit codes, the queue, the Evidence |
| `docs/adoption-guide.md` | What a team takes, changes and decides to bring this to its own app |
| `docs/known-limitations.md` | What is not proven yet |
| `docs/adr/` | One record per decision, with the reason and the rejected options |
| `docs/research/` | Research notes behind the decisions |
| `learnings/` | What setting things up taught us, and the traps, so it can be redone |
| `specs/` | The brief `spec-to-scenarios` saved for Spec #40 |
| `GLOSSARY.md` | The vocabulary |

## What this is not

- Not a framework proven on many apps. It has been shown on two small ones: the example app here, and one small app in a repo of its own.
- Not tested against real company apps in this repo: a first try on one is kept outside it.
- No video of a run. The screenshot and the UI tree dump are the Evidence.
- The two loops run on different Windows versions (Windows 11 in the Inner loop, Windows Server 2025 in the Outer loop). That risk is accepted and listed in [docs/known-limitations.md](docs/known-limitations.md).
