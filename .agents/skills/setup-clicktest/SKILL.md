---
name: setup-clicktest
description: "Set up Click tests from nothing to a green ./clicktest run: tools, logins, a Target (this Windows desktop, or an Azure VM over SSH), clicktest.config, and a new app's first Click test. Use when setting up, installing or configuring Click tests or the Run command, on a new machine, for a new Target, to get started, or when onboarding a new app."
metadata:
  version: 0.1.0
---

# Set up Click tests

Walk the person from where they stand to a green `./clicktest run`. [`docs/tutorial.md`](../../../docs/tutorial.md) (below: *the tutorial*) holds every command and the reason for it. This skill holds the order, the choices, **who** does each item, and how to verify it. Run each command from the tutorial section the item links to.

The skill is resumable: every time, start at step 0, and continue at the first item the doctor does not report as done.

## Rules

- **The person** does every login, every licence decision, and everything that creates a key or grants access. They type it in their own terminal. Ask for no secret in the chat, and write no secret, key, password, subscription id or IP address into the repo, a commit or an issue.
- **Ask first** before installing software on the person's machine (name the exact command), and before creating anything in Azure: it costs money.
- Several human-only items in a row: tell them one at a time and wait for each. If the person wants a guided script, generate one with the `wizard` skill, capturing no value into a file: these values stay with the person.

## 0. Read the starting point

```sh
bash .agents/skills/setup-clicktest/scripts/doctor.sh            # add --reach when CLICKTEST_TARGET is ssh://
bash .agents/skills/setup-clicktest/scripts/doctor.sh --root <their repo>   # for an app in another repo
```

It is read-only. `OK` is done, `MISS` and `BAD` are to do (each names the way that needs it and the fix for this OS), `INFO` is never a blocker. The `SUMMARY` line says whether `local` and `ssh` are ready. Ask nothing the report already answers.

Run it from this repo's checkout, also for an app in another repo. On a machine with nothing yet, the doctor is not there to run: do A1 to A3 below first (on a Mac, B1 and A2 to A3), then run it. On Windows, Git for Windows comes first, since everything here runs in Git Bash.

**Done when:** you know, for every line, whether it blocks the way the person will take.

## 1. Choose the way

| The doctor shows | Way |
|---|---|
| `os Windows`, no `over SSH` line | **A**: this Windows machine, `--target local`. The default: shortest, and the command the Outer loop runs. |
| `os macOS` or `os Linux` | **B**: an Azure Target over SSH. |
| `os Windows` and `desktop: ... over SSH` | **C**: the agent on the Target itself. |

Ask one question only if the doctor cannot decide: on Windows, B instead of A when the person's mouse and keyboard must stay free or several agents will test at once ([the table under "How it fits together"](../../../docs/tutorial.md#how-it-fits-together)). C needs a Way B Target first.

Separately: is the app under test this repo's front desk app (`clicktest.config` already names it) or another app (step 6)?

## 2. Show the plan, then wait

Before you change anything, show a short numbered plan built from the doctor's report and the checklist of the chosen way (plus step 6 for another app): each item marked **done**, **agent** or **person**, about how long the whole route takes (Way A: about 15 minutes; Way B: about an hour), and what costs money (Way B: the Azure VM, `Standard_D4s_v5`; a stopped VM costs only its disk; it stops itself at 18:00 UTC). Start when the person agrees.

## 3. Way A: this Windows machine

| # | Item | Who | Do | Verify |
|---|---|---|---|---|
| A1 | git, .NET 8 SDK, gh | agent, after asking; the person approves each Windows install prompt | [1.1](../../../docs/tutorial.md#11-install-the-tools), the commands in the doctor's `fix:` | in a new Git Bash, the "Expect" of 1.1; once cloned, doctor: `OK git`, `OK dotnet 8.0...`, `OK gh` |
| A2 | GitHub login | person: `gh auth login` | [1.2](../../../docs/tutorial.md#12-the-repo) | doctor: `OK gh logged in` |
| A3 | Clone, unit tests | agent | [1.2](../../../docs/tutorial.md#12-the-repo) | the unit tests pass |
| A4 | Hands off | person, told by the agent | the run takes over the mouse and keyboard ([1.3](../../../docs/tutorial.md#13-run-the-click-tests-on-your-own-desktop)) | the person says go |

Then the finish line (step 5) with `--target local`. After that, the Outer loop needs nothing installed: [Part 2](../../../docs/tutorial.md#part-2-the-outer-loop-every-pull-request).

## 4. Way B: an Azure Target over SSH

| # | Item | Who | Do | Verify |
|---|---|---|---|---|
| B1 | az, gh, git, .NET, Tailscale | agent, after asking | [3.1](../../../docs/tutorial.md#31-install-the-tools-on-your-machine), the doctor's `fix:` | doctor: `OK` for each |
| B2 | SSH key | agent, telling the person | [3.2](../../../docs/tutorial.md#32-an-ssh-key) | doctor: `OK ssh-key` |
| B3 | Logins: GitHub, Azure, Tailscale | person, one at a time: `gh auth login`, `az login`, the Tailscale icon | [1.2](../../../docs/tutorial.md#12-the-repo), [3.3](../../../docs/tutorial.md#33-azure-login-and-the-windows-licence), [3.1](../../../docs/tutorial.md#31-install-the-tools-on-your-machine) | doctor: `OK gh logged in`, `OK az logged in`, `OK tailscale connected` |
| B4 | Is there a Target already? | agent. The scripts use the az CLI's current subscription; if the person means another one, they run `az account set --subscription "<name>"` | `infra/azure/start-vm.sh --list` | a server in state `VM running` or `VM deallocated`: skip to B9. `not found`: go on |
| B5 | Windows licence | person decides; unsure means the default, Windows Server | [3.3](../../../docs/tutorial.md#33-azure-login-and-the-windows-licence) | a yes or no, kept out of the repo |
| B6 | Tailscale auth key | person | [3.4](../../../docs/tutorial.md#34-a-tailscale-auth-key) | the person has the key |
| B7 | Create the VM | **ask first: it costs money.** The agent writes the exact command; the person runs it in their own terminal, so the key and the one-time password stay out of the chat | [3.5](../../../docs/tutorial.md#35-create-the-machine) | `Done.` and the address; the person saved the password |
| B8 | Disable key expiry | person | [3.6](../../../docs/tutorial.md#36-stop-tailscale-from-logging-the-target-out) | the person confirms |
| B9 | Start it, Readiness check | agent (the `start-server` skill) | [4.1](../../../docs/tutorial.md#41-start-it-and-run-the-readiness-check) | `Target is ready.` |
| B10 | Screen size | agent | [4.2](../../../docs/tutorial.md#42-set-the-screen-size-once-per-vm) | `Resolution: 1280x1024` |
| B11 | Name the Target | agent, telling the person which shell file it edits | [4.3](../../../docs/tutorial.md#43-name-the-target-once) | `CLICKTEST_TARGET=ssh://agent@<vm>` in front of the doctor, `--reach --require ssh`, exits 0 (the agent's own shell reads the file only when it restarts) |
| B12 | A pushed, clean commit | agent; ask before pushing work | [Part 5](../../../docs/tutorial.md#part-5-way-b-the-inner-loop-over-ssh) | `git status --short` is empty, nothing unpushed |

Then the finish line (step 5).

**Way C** (the agent on the Target), after B9: the agent runs [6.1](../../../docs/tutorial.md#61-install-the-tools); the person does the two logins of [6.2](../../../docs/tutorial.md#62-log-in) in their own SSH session; the agent runs [6.3](../../../docs/tutorial.md#63-clone-and-check) until `Ready.`. Then, in that SSH session ([6.4](../../../docs/tutorial.md#64-work-there)), the doctor shows `local: not ready` (an SSH shell has no Desktop session) and `ssh: ready` with `ssh://agent@localhost`. That is correct. Then the finish line (step 5).

## 5. The finish line, for every way

1. `./clicktest check` (Way A: `./clicktest check --target local`) prints `Target is ready.`
2. `./clicktest run` (Way A: `--target local`), with a Bash timeout of 600000 ms, exits 0. The last line is `Evidence: evidence/<run-id>`.
3. Open one screenshot and tell the person what it shows. Way A: `find evidence/<run-id> -name '*.png'`; ways B and C: the top of `evidence/<run-id>/`. It must show the app in the state its Scenario names, not a Windows setup screen ([1.4](../../../docs/tutorial.md#14-look-at-the-screenshots)).
4. Tell the person what comes next: the `click-test` skill to write a Click test for a Scenario; the `start-server` skill when the VM is stopped (every evening); "Disconnect to console" before closing Remote Desktop ([4.4](../../../docs/tutorial.md#44-if-you-use-remote-desktop)).

## 6. Another app, in the person's own repo

Clone the person's repo beside this one and work in a branch of it; this repo stays the source to copy from. If the repo is not theirs, the rules of [Part 7](../../../docs/tutorial.md#part-7-another-app) apply first.

**The person decides**, before you copy anything:

- which solution builds the app, and where the Click test project lives and what it is called;
- the app's start state for a test: the data it opens and any fixed date. The copied `ClickTestBase` and explore scripts start the front desk app with `--database` and `--today`; the new app's own arguments replace them;
- the first Scenario;
- whether a pull request gets only the Evidence artifact or also the per-Scenario comment (that brings `src/PrComment*`);
- a test account, if the app sits behind a sign-in ([7.3](../../../docs/tutorial.md#73-look-at-the-app-before-writing-a-scenario)).

If the app does not build with `dotnet build` (an older .NET Framework app), see [7.2](../../../docs/tutorial.md#72-build-it) first.

| # | Item | Who | Do | Verify |
|---|---|---|---|---|
| N1 | The Run command: `clicktest`, `lib/clicktest/`, `clicktest.config` | agent | [adoption guide 2](../../../docs/adoption-guide.md#2-the-run-command) | doctor `--root`: `OK run-command` |
| N2 | The four `CLICKTEST_` lines | agent | [run-command.md](../../../docs/run-command.md#another-apps-click-tests); `CLICKTEST_APP_EXE` is the Release build's path | doctor: `OK` for SOLUTION, PROJECT, FILTER (PROJECT turns `OK` once N4 exists) |
| N3 | The first Spec: one issue, one Scenario `AS-1` in a fenced `gherkin` block | agent drafts, person agrees | [7.4](../../../docs/tutorial.md#74-write-the-spec-and-the-click-tests) step 1; the `spec-to-scenarios` skill if installed | the person approves the Scenario |
| N4 | The Click test project, with `tests/FrontDesk.ClickTests/Shared/` (`ClickTestBase`, `ClickTestEvidence`, `ClickTestWait`) as its start | agent | [7.4](../../../docs/tutorial.md#74-write-the-spec-and-the-click-tests) step 2, [adoption guide 3](../../../docs/adoption-guide.md#3-the-first-click-test) | `dotnet build` of it succeeds on Windows |
| N5 | The `click-test` skill and its explore scripts, adapted to the app's start arguments | agent | [adoption guide 5](../../../docs/adoption-guide.md#5-the-agent) | `explore-app.sh start` opens the app |
| N6 | The first `AutomationId`s and the first Click test | agent, handing over to the `click-test` skill | that skill | the finish line (step 5) is green |
| N7 | The Outer loop workflow | agent, then a pull request the person opens or approves | [adoption guide 4](../../../docs/adoption-guide.md#4-the-outer-loop), [Part 2](../../../docs/tutorial.md#part-2-the-outer-loop-every-pull-request) | the pull request's checks are green |

N5 and N6 need a Target from way A, B or C. Commit N1 to N7 in the person's branch; ask before pushing it.

## When it fails

| Exit or symptom | Meaning | Fix |
|---|---|---|
| exit 1 | a Click test failed | its screenshot and UI tree in the Evidence ([1.3](../../../docs/tutorial.md#13-run-the-click-tests-on-your-own-desktop)) |
| exit 2 | the build failed | `build-output.log` in the Evidence ([1.3](../../../docs/tutorial.md#13-run-the-click-tests-on-your-own-desktop)) |
| exit 3 | the Target is not ready or not reachable | [4.1](../../../docs/tutorial.md#41-start-it-and-run-the-readiness-check) "If not"; a Desktop session reason: `./clicktest restore` ([4.4](../../../docs/tutorial.md#44-if-you-use-remote-desktop)) |
| exit 4 | timeout | the screenshot or the build log ([1.3](../../../docs/tutorial.md#13-run-the-click-tests-on-your-own-desktop)) |
| exit 5 | a wrong call: no Target, a bad address, a dirty tree or an unpushed commit | read the message; [4.3](../../../docs/tutorial.md#43-name-the-target-once), [Part 5](../../../docs/tutorial.md#part-5-way-b-the-inner-loop-over-ssh) |
| exit 6 | another run holds the Target | wait, or `--wait <minutes>` ([Part 5](../../../docs/tutorial.md#part-5-way-b-the-inner-loop-over-ssh)) |
| VM running, SSH never answers | Tailscale on the VM logged out | [4.1](../../../docs/tutorial.md#41-start-it-and-run-the-readiness-check) "If not", then [3.6](../../../docs/tutorial.md#36-stop-tailscale-from-logging-the-target-out) |
| green tests, screenshots show a Windows setup screen | the privacy screen covers the app | [Part 8](../../../docs/tutorial.md#part-8-traps-already-found) |
| `ssh` hangs, on Windows | Windows' own `ssh.exe` | Git Bash's `ssh` ([3.1](../../../docs/tutorial.md#31-install-the-tools-on-your-machine)) |
| `dotnet run` fails on a Mac with only .NET 10 | the tools target .NET 8 | `DOTNET_ROLL_FORWARD=Major` ([3.1](../../../docs/tutorial.md#31-install-the-tools-on-your-machine)) |
| small, hard-to-read screenshots | the VM's 1024x768 desktop | [4.2](../../../docs/tutorial.md#42-set-the-screen-size-once-per-vm) |

Anything else: [Part 8](../../../docs/tutorial.md#part-8-traps-already-found).
