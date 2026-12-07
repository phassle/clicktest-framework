---
name: setup-clicktest
description: "Set up Click tests from nothing to a green ./clicktest run: tools, logins, a Target (this Windows desktop, or an Azure VM over SSH), clicktest.config, and a new app's first Click test. Use when setting up, installing or configuring Click tests or the Run command, on a new machine, for a new Target, to get started, or when onboarding a new app."
metadata:
  version: 0.3.0
---

# Set up Click tests

Walk the person from where they stand to a green `./clicktest run`. [`docs/tutorial.md`](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md) in clicktest-framework, where this framework comes from (below: *the tutorial*), holds every command and the reason for it. This skill holds the order, the choices, **who** does each item, and how to verify it. Run each command from the tutorial section the item links to.

The skill is resumable: every time, start at step 0, and continue at the first item the doctor does not report as done.

## Rules

- **The person** does every login, every licence decision, and everything that creates a key or grants access. They type it in their own terminal. Ask for no secret in the chat, and write no secret, key, password, subscription id or IP address into the repo, a commit or an issue.
- **Ask first** before installing software on the person's machine (name the exact command), and before creating anything in Azure: it costs money.
- Several human-only items in a row: tell them one at a time and wait for each. If the person wants a guided script, generate one with the `wizard` skill, capturing no value into a file: these values stay with the person.

## 0. Read the starting point

```sh
bash .agents/skills/setup-clicktest/scripts/doctor.sh            # add --reach when CLICKTEST_TARGET is ssh://
bash .agents/skills/setup-clicktest/scripts/doctor.sh --root <their repo>   # for an app in another repo, from clicktest-framework
```

It is read-only. `OK` is done, `MISS` and `BAD` are to do (each names the way that needs it and the fix for this OS), `INFO` is never a blocker. The `SUMMARY` line says whether `local` and `ssh` are ready. Ask nothing the report already answers.

Run it from the repo's root: clicktest-framework, or a repo the framework was installed into (it carries this skill and the doctor). On a machine with nothing yet, the doctor is not there to run: the person follows [Before you start](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#before-you-start-a-machine-with-nothing-on-it) first (Git, gh, the GitHub login and the clone), then runs it.

**Done when:** you know, for every line, whether it blocks the way the person will take.

## 1. Choose the way

| The doctor shows | Way |
|---|---|
| `os Windows`, no `over SSH` line | **A**: this Windows machine, `--target local`. The default: shortest, and the command the Outer loop runs. |
| `os macOS` or `os Linux` | **B**: an Azure Target over SSH. |
| `os Windows` and `desktop: ... over SSH` | **C**: the agent on the Target itself. |

Ask one question only if the doctor cannot decide: on Windows, B instead of A when the person's mouse and keyboard must stay free or several agents will test at once ([the table under "How it fits together"](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#how-it-fits-together)). C needs a Way B Target first.

Separately: does the repo already have Click tests for the app under test (the doctor shows `OK run-command` and `OK` for `CLICKTEST_SOLUTION` and `CLICKTEST_PROJECT`)? If not, step 6 brings them to the person's own app.

## 2. Show the plan, then wait

Before you change anything, show a short numbered plan built from the doctor's report and the checklist of the chosen way (plus step 6 for another app): each item marked **done**, **agent** or **person**, about how long the whole route takes (Way A: about 15 minutes; Way B: about an hour), and what costs money (Way B: the Azure VM, `Standard_D4s_v5`; a stopped VM costs only its disk; it stops itself at 18:00 UTC). Start when the person agrees.

## 3. Way A: this Windows machine

| # | Item | Who | Do | Verify |
|---|---|---|---|---|
| A1 | git, .NET 10 SDK, gh | agent, after asking; the person approves each Windows install prompt | [1.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#11-install-the-tools), the commands in the doctor's `fix:` | in a new Git Bash, the "Expect" of 1.1; once cloned, doctor: `OK git`, `OK dotnet 10.0...`, `OK gh` |
| A2 | GitHub login | person: `gh auth login` | [1.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#12-the-repo) | doctor: `OK gh logged in` |
| A3 | Clone, unit tests | agent | [1.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#12-the-repo) | the unit tests pass |
| A4 | Readiness check | agent | [1.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#13-check-that-your-desktop-is-ready): `./clicktest check --target local` | `Target is ready.` |
| A5 | Hands off | person, told by the agent | the run takes over the mouse and keyboard ([1.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#14-run-the-click-tests-on-your-own-desktop)) | the person says go |

Then the finish line (step 5) with `--target local`. After that, the Outer loop needs nothing installed: [Part 2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-2-the-outer-loop-every-pull-request).

## 4. Way B: an Azure Target over SSH

| # | Item | Who | Do | Verify |
|---|---|---|---|---|
| B1 | az, gh, git, .NET, Tailscale | agent, after asking | [3.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#31-install-the-tools-on-your-machine), the doctor's `fix:` | doctor: `OK` for each |
| B2 | SSH key | agent, telling the person | [3.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#32-an-ssh-key) | doctor: `OK ssh-key` |
| B3 | Logins: GitHub, Azure, Tailscale | person, one at a time: `gh auth login`, `az login`, the Tailscale icon | [1.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#12-the-repo), [3.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#33-azure-login-and-the-windows-licence), [3.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#31-install-the-tools-on-your-machine) | doctor: `OK gh logged in`, `OK az logged in`, `OK tailscale connected` |
| B4 | Is there a Target already? | agent. The scripts use the az CLI's current subscription; if the person means another one, they run `az account set --subscription "<name>"` | `infra/azure/start-vm.sh --list` | a server in state `VM running` or `VM deallocated`: skip to B9. `not found`: go on |
| B5 | Windows licence | person decides; unsure means the default, Windows Server | [3.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#33-azure-login-and-the-windows-licence) | a yes or no, kept out of the repo |
| B6 | Tailscale auth key | person | [3.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#34-a-tailscale-auth-key) | the person has the key |
| B7 | Create the VM | **ask first: it costs money.** The agent writes the exact command with a placeholder for the key; the person runs it in their own terminal, so the key and the one-time password stay out of the chat | [3.5](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#35-create-the-machine) | the person saw `Done.` and saved the password; the agent runs the check at the end of 3.5 |
| B8 | Disable key expiry | person | [3.6](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#36-stop-tailscale-from-logging-the-target-out) | the person confirms |
| B9 | Start it, Readiness check | agent (the `start-server` skill) | [4.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#41-start-it-and-run-the-readiness-check) | `Target is ready.` |
| B10 | Screen size | agent | [4.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#42-set-the-screen-size-once-per-vm) | `Resolution: 1280x1024` |
| B11 | Name the Target | agent, telling the person which shell file it edits | [4.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#43-name-the-target-once) | `CLICKTEST_TARGET=ssh://agent@<vm>` in front of the doctor, `--reach --require ssh`, exits 0 (the agent's own shell reads the file only when it restarts) |
| B12 | A pushed, clean commit | agent; ask before pushing work | [Part 5](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-5-way-b-the-inner-loop-over-ssh) | `git status --short` is empty, nothing unpushed |

Then the finish line (step 5).

**Way C** (the agent on the Target), after B9: the agent runs [6.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#61-install-the-tools); the person does the two logins of [6.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#62-log-in) in their own SSH session; the agent runs [6.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#63-clone-and-check) until `Ready.`. Then, in that SSH session ([6.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#64-work-there)), the doctor says the shell came in over SSH: `--target local` reaches the Desktop session through a scheduled task while someone is logged on to it (`./clicktest check --target local` tells), and `ssh://agent@localhost` also works, requiring a clean tree and a pushed commit. Then the finish line (step 5).

## 5. The finish line, for every way

1. `./clicktest check` (Way A: `./clicktest check --target local`) prints `Target is ready.`
2. `./clicktest run` (Way A: `--target local`), with a Bash timeout of 600000 ms, exits 0. The last line is `Evidence: evidence/<run-id>`.
3. Open one screenshot and tell the person what it shows: `find evidence/<run-id> -name '*.png'`. It must show the app in the state its Scenario names, not a Windows setup screen ([1.5](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#15-look-at-the-screenshots)).
4. Tell the person what comes next: the `click-test` skill to write a Click test for a Scenario; the `start-server` skill when the VM is stopped (every evening); "Disconnect to console" before closing Remote Desktop, or `./clicktest restore` if they forgot ([4.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#44-if-you-use-remote-desktop)).

## 6. Another app, in the person's own repo

Clone clicktest-framework beside the person's repo, and work in a branch of theirs. Its `tools/install.sh` copies the framework in and fills in the app's names; the steps are [Part 7 of the tutorial](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-7-your-own-app-in-your-own-repo), and what a team takes, changes and decides is the [adoption guide](https://github.com/phassle/clicktest-framework/blob/develop/docs/adoption-guide.md). If the repo is not theirs, follow [Part 8](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-8-someone-elses-app-built-on-the-target) instead, and its rules first.

**The person decides**, before you install anything: the list at the top of [Part 7](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-7-your-own-app-in-your-own-repo) (the app's project, its start state, the first Scenario, a test account).

If the app does not build with `dotnet build` (an older .NET Framework app), see [8.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#82-build-it) first.

| # | Item | Who | Do | Verify |
|---|---|---|---|---|
| N1 | Install the framework | agent | [7.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#71-run-the-installer): `bash tools/install.sh <their repo> --app-project <path to the app's .csproj>` | it ends with `Now fill in:`; doctor `--root`: `OK run-command`, `OK` for SOLUTION, PROJECT, FILTER |
| N2 | The first Spec: one issue, one Scenario `AS-1` in a fenced `gherkin` block | agent drafts, person agrees | [7.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#72-the-first-spec-and-scenario) | the person approves the Scenario |
| N3 | Explore the app; add the `AutomationId`s it lacks | agent, with the `click-test` skill | [7.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#73-look-at-the-app-and-add-its-automationids) | every control the Scenario needs has one |
| N4 | Fill in the page object, the test and the start state | agent, with the `click-test` skill | [7.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#74-fill-in-the-click-test-project) | `dotnet build` of the Click test project succeeds |
| N5 | The Inner loop | agent | [7.5](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#75-run-them-the-inner-loop) | the finish line (step 5) is green |
| N6 | The Outer loop | agent, then a pull request the person opens or approves | [7.6](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#76-the-outer-loop) | the pull request's checks are green and the comment shows `AS-1` |

N3 and N5 need a Target from way A, B or C. Commit N1 to N4 in the person's branch; ask before pushing it. To update the framework later: [7.7](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#77-update-the-framework).

## When it fails

| Exit or symptom | Meaning | Fix |
|---|---|---|
| exit 1 | a Click test failed | its screenshot and UI tree in the Evidence ([1.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#14-run-the-click-tests-on-your-own-desktop)) |
| exit 2 | the build failed | `build-output.log` in the Evidence ([docs/run-command.md](https://github.com/phassle/clicktest-framework/blob/develop/docs/run-command.md)) |
| exit 3 | the Target is not ready or not reachable | Way A: the reasons `./clicktest check --target local` prints ([1.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#13-check-that-your-desktop-is-ready)); ways B and C: [4.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#41-start-it-and-run-the-readiness-check) "If not", and for a Desktop session reason `./clicktest restore` ([4.4](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#44-if-you-use-remote-desktop)), which reboots the Target and waits |
| exit 4 | timeout | the screenshot or the build log ([docs/run-command.md](https://github.com/phassle/clicktest-framework/blob/develop/docs/run-command.md)) |
| exit 5 | a wrong call: no Target, a bad address, a dirty tree or an unpushed commit | read the message; [4.3](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#43-name-the-target-once), [Part 5](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-5-way-b-the-inner-loop-over-ssh) |
| exit 6 | another run holds the Target, also in `local` mode | wait, or `--wait <minutes>` ([Part 5](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-5-way-b-the-inner-loop-over-ssh)) |
| VM running, SSH never answers | Tailscale on the VM logged out | [4.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#41-start-it-and-run-the-readiness-check) "If not", then [3.6](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#36-stop-tailscale-from-logging-the-target-out) |
| green tests, screenshots show a Windows setup screen | the privacy screen covers the app | [Part 9](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-9-traps-already-found) |
| `ssh` hangs, on Windows | Windows' own `ssh.exe` | Git Bash's `ssh` ([3.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#31-install-the-tools-on-your-machine)) |
| `dotnet run` fails on a Mac with only a newer .NET | the tools target .NET 10 | `brew install --cask dotnet-sdk@10`, or `DOTNET_ROLL_FORWARD=Major` ([3.1](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#31-install-the-tools-on-your-machine)) |
| small, hard-to-read screenshots | the VM's 1024x768 desktop | [4.2](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#42-set-the-screen-size-once-per-vm) |

Anything else: [Part 9](https://github.com/phassle/clicktest-framework/blob/develop/docs/tutorial.md#part-9-traps-already-found).
