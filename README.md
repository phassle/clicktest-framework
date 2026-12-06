# App-QA-POC

A working demo of how an AI coding agent can test a Windows desktop app (.exe) for real: start it, click in it, and see what it showed.

The demo takes one feature from a written requirement to a merged pull request. Along the way the agent verifies its own work against the running app, and a reviewer sees the result per requirement.

> **Status:** [Spec #40](https://github.com/phassle/App-QA-POC/issues/40) is done: the front desk app goes from a Spec to a green pull request, with both loops working. Later work (the agent on the Target, the evidence page, a real app) is listed under [What works today](#what-works-today). To set it all up yourself, follow [`docs/tutorial.md`](docs/tutorial.md).

## The problem

Teams that maintain Windows desktop apps say AI-assisted coding works poorly for them. The agent can write code, but it cannot run the app, so it cannot see whether the code works. It guesses.

```mermaid
flowchart LR
    A["Agent writes code"] --> B{"Can it run<br/>the Windows app?"}
    B -- "No (today)" --> C["It guesses.<br/>A person tests by hand."]
    B -- "Yes (this demo)" --> D["It runs a Click test<br/>and sees the result."]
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
| Command | `clicktest run --target ssh://user@host` | `clicktest run --target local` |
| What is tested | The pushed commit, from a clean working tree | The pull request's commit |
| Where the Evidence ends up | `evidence/<run-id>/` in the checkout | A build artifact, linked from the comment |

## What one run does

This is the Inner loop: one `clicktest run` from a Mac against the Target.

```mermaid
sequenceDiagram
    participant A as Agent on the Mac
    participant C as clicktest run
    participant T as Target (over SSH)
    participant D as Desktop session
    participant App as The app

    A->>C: clicktest run
    C->>C: Stop if the commit is unpushed or the tree is dirty
    C->>T: Readiness check
    T-->>C: Ready, 1024x768
    C->>T: Fetch the commit and build it
    C->>T: Start the tests through a scheduled task
    T->>D: The task runs in the Desktop session
    D->>App: Start the app
    D->>App: Click, type, read (UI Automation)
    App-->>D: What the window shows
    D-->>T: Screenshot, test report, exit code
    T-->>C: Evidence copied back
    C-->>A: Exit code, then "Evidence: evidence/<run-id>"
```

**Why the scheduled task?** A command sent over SSH runs in a session with no desktop, so it cannot open a window. The scheduled task is the way into the Desktop session, where the app can show its window and be clicked.

### What the exit code tells the agent

The agent must know whether to fix its code or report the machine. So each kind of failure has its own code.

| Code | Meaning | What the agent does |
|---|---|---|
| 0 | Every Click test passed | Continue |
| 1 | At least one Click test failed | Read the Evidence, fix the code |
| 2 | The build failed | Fix the code |
| 3 | The Target is not ready or cannot be reached | Report it. Do not change the code |
| 4 | Timeout (the build or the test step ran over `--timeout`) | Look at the desktop screenshot (test-step timeout) or the build log (build-step timeout) |
| 5 | The call is wrong: no Target, bad address, unpushed commit or dirty tree | Fix the call |
| 6 | The Target is busy | Wait, or report |

### What the Evidence holds

```
evidence/<run-id>/
├── test output and exit code
├── the TRX test report
└── one folder per Click test
    ├── screenshot.png      always
    └── ui-tree.txt         only when the test failed
```

The folder is gitignored. The run id is the start time, the short commit hash and four random characters, so Evidence always belongs to a known commit.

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

On each pull request, one comment, **Acceptance Scenarios (BDD) for Spec #&lt;n&gt;**, shows the result per Scenario with its screenshot. It is updated on every push. The same Scenarios, each beside its screenshot, are on one page, `evidence.html`, in the run's Evidence artifact ([#69](https://github.com/phassle/App-QA-POC/issues/69)).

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

Each run has its own folder on the Target for its code, build and Evidence, so no agent sees another's work. A run that died stops blocking the Target after a known time.

## How an agent finds its way in the app

Before it writes a Click test, the agent looks at the running app with four small scripts. Each does one thing.

```mermaid
flowchart LR
    S1["Start or stop the app<br/>with a chosen database and date"] --> S2["Take a screenshot<br/>of the window"]
    S2 --> S3["Dump the UI tree<br/>type, name, AutomationId, state"]
    S3 --> S4["Try one action<br/>click, type or read by AutomationId"]
    S4 --> W["Write the Click test"]
```

A `click-test` skill holds these scripts and the rules above. No MCP server is built.

## The demo app

The app under test is a **front desk app** for check-in, built as WinForms on .NET 8 so it feels like the legacy apps teams maintain. It gets three features, in this order:

1. Search for a member by name. **Built** ([#46](https://github.com/phassle/App-QA-POC/issues/46)).
2. See the member's subscription status. **Built** ([#49](https://github.com/phassle/App-QA-POC/issues/49)).
3. Check the member in. **Built** ([#52](https://github.com/phassle/App-QA-POC/issues/52)).

It reads a checked-in fixture database directly (plain SQL, no ORM; see `fixtures/front-desk/NOTE.md` and [ADR 0005](docs/adr/0005-front-desk-data-source-and-ui-framework.md) for why that fixture is a mock, not beefcake's own seed), and takes `--database <path>` and `--today <YYYY-MM-DD>` so a Click test sees the same data every run.

A **trivial app** stood in before it: one button that changes a label, used to prove the loops work ([#41](https://github.com/phassle/App-QA-POC/issues/41)). It has been retired now that the front desk app exists.

## What works today

Last updated 6 December 2026.

| Step | Ticket | State |
|---|---|---|
| Trivial app with one Click test, green on the hosted runner | [#41](https://github.com/phassle/App-QA-POC/issues/41) | Done, then retired by #46 once the front desk app replaced it |
| An Azure Target that passes the Readiness check | [#42](https://github.com/phassle/App-QA-POC/issues/42) | Done. `vm-appqapoc-01` passes; its screen is 1280x1024 (`infra/azure/set-resolution.sh`) |
| `clicktest run` over SSH | [#43](https://github.com/phassle/App-QA-POC/issues/43) | Done. Green from a Mac against the Target |
| Restore command, and leaving Remote Desktop safely | [#44](https://github.com/phassle/App-QA-POC/issues/44) | Done. Shown live: a disconnected session is restored by a reboot, because `tscon` over SSH does not reconnect it. See [ADR 0003](docs/adr/0003-run-over-ssh.md) |
| A deliberate bug turns both loops red | [#45](https://github.com/phassle/App-QA-POC/issues/45) | Done. `clicktest run --target local` built; both loops demonstrated red, then green |
| Front desk app: search for a member | [#46](https://github.com/phassle/App-QA-POC/issues/46) | Done. Four Click tests (AS-1, AS-4, AS-5, AS-6), fixture is a mock (see known limitations) |
| Pull request comment per Scenario | [#47](https://github.com/phassle/App-QA-POC/issues/47) | Done. See [ADR 0008](docs/adr/0008-pr-comment-per-scenario.md) |
| Explore scripts and the `click-test` skill | [#48](https://github.com/phassle/App-QA-POC/issues/48) | Done |
| Subscription status, built by an agent alone | [#49](https://github.com/phassle/App-QA-POC/issues/49) | Done |
| Several agents on one Target: the queue | [#50](https://github.com/phassle/App-QA-POC/issues/50) | Done. Lock, wait/stale-takeover, per-run-folder cleanup and `restore`'s refusal built; two simultaneous runs (one building while the other tests) demonstrated live, see [ADR 0007](docs/adr/0007-queue-lock-and-isolation.md) |
| `spec-to-scenarios` fits a desktop Spec | [#51](https://github.com/phassle/App-QA-POC/issues/51) | Done |
| Check in a member, and the demo steps | [#52](https://github.com/phassle/App-QA-POC/issues/52) | Done. Four Click tests (AS-3, AS-10, AS-11, AS-12), green on the real Target; a second deliberate-bug pull request ([#61](https://github.com/phassle/App-QA-POC/pull/61)) showed the counter-example and is now closed; see [ADR 0011](docs/adr/0011-check-in-and-demo-wrap-up.md) and `docs/demo-steps.md` |
| Adoption guide and known limitations | [#53](https://github.com/phassle/App-QA-POC/issues/53) | Done. `docs/adoption-guide.md`, the choices table and [ADR 0012](docs/adr/0012-adoption-guide-and-follow-ups.md); follow-ups [#62](https://github.com/phassle/App-QA-POC/issues/62)/[#63](https://github.com/phassle/App-QA-POC/issues/63) opened, parked issues [#15](https://github.com/phassle/App-QA-POC/issues/15)-[#18](https://github.com/phassle/App-QA-POC/issues/18) commented and left open |
| The coding agent on the Target (discovery) | [#67](https://github.com/phassle/App-QA-POC/issues/67) | Shown live: Claude Code on the Target ran `clicktest run` against `ssh://agent@localhost`, 12 of 12 green. Setup is `infra/azure/setup-agent.sh`; see [ADR 0013](docs/adr/0013-agent-on-the-target-over-ssh.md) |
| Evidence page per pull request | [#69](https://github.com/phassle/App-QA-POC/issues/69) | Done. `evidence.html` in the artifact, screenshots in the comment from the branch `evidence-pr-<n>`, deleted when the pull request closes; see [ADR 0014](docs/adr/0014-evidence-page-and-evidence-branch.md) |
| A real app: TimeXtender Data Integration (experiment) | [#77](https://github.com/phassle/App-QA-POC/issues/77) | Its Sign In dialog: 4 of 4 Click tests green in the Inner loop, Outer loop faked from the Mac ([#80](https://github.com/phassle/App-QA-POC/pull/80)). Built from its own repo on the Target, none of its code here; past the sign-in waits for a test account. See `learnings/2026-12-06-tdi-build-on-the-target.md` |
| The Target picks up Specs by itself | [#68](https://github.com/phassle/App-QA-POC/issues/68) | Parked |
| Freehand instead of Claude Code, in a container | [#78](https://github.com/phassle/App-QA-POC/issues/78), [#79](https://github.com/phassle/App-QA-POC/issues/79) | Discovery, not started |

The order the tickets depend on each other:

```mermaid
flowchart LR
    T41["41 Trivial app"] --> T43["43 Run over SSH"]
    T42["42 Azure Target"] --> T43
    T42 --> T51["51 spec-to-scenarios"]
    T43 --> T44["44 Restore"]
    T41 --> T45["45 Deliberate bug"]
    T43 --> T45
    T44 --> T50["50 Queue"]
    T45 --> T46["46 Front desk: search"]
    T46 --> T47["47 PR comment"]
    T46 --> T48["48 Explore scripts + skill"]
    T47 --> T49["49 Subscription status"]
    T48 --> T49
    T49 --> T52["52 Check-in + demo steps"]
    T50 --> T52
    T51 --> T52
    T52 --> T53["53 Adoption guide"]
```

## Try what exists

The full setup, step by step (for a person or an agent), is [`docs/tutorial.md`](docs/tutorial.md): from an empty Mac to a Target in Azure, the Inner and Outer loops, the agent on the Target, and another app (TimeXtender Data Integration) as a worked example.

Check that a Target can run Click tests:

```bash
export CLICKTEST_TARGET=ssh://<user>@<host>
./clicktest check
```

It prints the screen resolution and `Target is ready.`, or the reasons it is not.

Run the script tests, and the front desk app's logic unit tests, on a Mac:

```bash
bash tests/run.sh
dotnet test tests/FrontDesk.Core.Tests/FrontDesk.Core.Tests.csproj
```

Run every test, including the Windows-only AutomationId check, on a Windows machine with a desktop:

```bash
dotnet test FrontDesk.sln
```

## Where things are

| Path | What it holds |
|---|---|
| `clicktest`, `lib/clicktest/` | The Run command and the Readiness check |
| `src/FrontDesk/` | The front desk app (thin WinForms forms) |
| `src/FrontDesk.Core/` | Its logic: the clock, the fixture data reader, member search -- a plain `net8.0` project, so `dotnet test` runs on a Mac |
| `tests/FrontDesk.Core.Tests/` | Unit tests for that logic (TDD) |
| `tests/FrontDesk.ClickTests/` | The Click tests, the page objects and the shared base class/wait helper/Evidence capture |
| `tests/Tdi.ClickTests/` | Click tests for a real app, TimeXtender Data Integration's Sign In dialog (Spec #77); the app itself is built on the Target |
| `tests/FrontDesk.UnitTests/` | The test that checks every form's controls' `AutomationId` names |
| `fixtures/front-desk/` | The checked-in fixture database, its build script, and the note on why it is a mock |
| `tests/clicktest/`, `tests/azure/`, `tests/fixtures/` | Tests for the scripts and the fixture |
| `.github/workflows/` | The Outer loop |
| `infra/azure/` | Scripts that create a Target in Azure, with their own README |
| `docs/adr/` | One record per decision, with the reason and the rejected options |
| `docs/known-limitations.md` | What the demo does not prove |
| `docs/research/` | Research notes behind the decisions |
| `learnings/` | What setting things up taught us, and the traps, so it can be redone |
| `docs/tutorial.md` | The whole setup, step by step, with the expected result of each step |
| `docs/adoption-guide.md` | How to set up the same thing for a different app |
| `GLOSSARY.md` | The vocabulary |
| `specs/` | Briefs for the Specs |

## What this demo is not

- Not a finished framework. It has to work for the demo app only.
- Tested against one real company app only as far as its Sign In dialog ([#77](https://github.com/phassle/App-QA-POC/issues/77)).
- No video of a run. The screenshot and the UI tree dump are the Evidence.
- The two loops run on different Windows versions (Windows 11 in the Inner loop, Windows Server 2025 in the Outer loop). That risk is accepted and listed in [docs/known-limitations.md](docs/known-limitations.md).
