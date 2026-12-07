# The Run command is a PowerShell engine on the machine that runs the tests, with a thin bash client

**Context.** The Run command was written in bash. On a Windows Target it worked by sending small PowerShell templates over SSH, one per action (probe, lock, build, test, screenshot, restore, explore), with values pasted into them, and by keeping two code paths: `local` mode did the work in bash on the caller's machine, `ssh://` mode did it through the templates. The two modes behaved differently (only `ssh://` took the lock and ran the Readiness check, only `local` had no build timeout), a fix had to be made twice, and every template crossed a quoting boundary that Windows PowerShell 5.1 handles badly (it drops empty native arguments, and nested quotes break). `restore` tried to move a disconnected session to the console with `tscon` first, which never reconnects a session from an SSH shell.

**Decision.**

- The engine of the Run command is Windows PowerShell 5.1, in `lib/clicktest/win/`, and it runs on the machine where the Click tests run. `check`, `run`, `restore` and `explore` are commands of that engine.
- The caller's bash (`clicktest` and `lib/clicktest/client.sh`) is a thin client: it parses the call, checks the caller-side preconditions (a pushed commit, a clean tree), sends the code, starts the engine and copies the Evidence back. For `local` it starts the engine directly.
- The engine travels with the commit: `ssh://` mode sends the commit with `git archive`, and the engine inside it runs. Nothing is installed on the Target, and a Target never runs an engine older than the code it tests.
- There is one way to reach the Desktop session, chosen by the engine from its own session: session 0 (SSH) goes through a scheduled task with `/it`; any other session runs directly.
- Every run takes the lock, `local` too, and runs the Readiness check after taking it.
- `restore` is check, reboot, wait: a ready Target is left alone; otherwise the client reboots it and waits until the Readiness check passes. Auto-logon brings the Desktop session back.

**Why.** One engine means one behaviour in both modes and one place to fix a bug. PowerShell on the Target calls UI Automation, Task Scheduler and the process table directly, without a quoting layer in between. Values that must survive 5.1's argument handling (explore's `--text`) travel base64-encoded. The bash client stays because callers are on macOS and Linux, and because Git Bash on the Target already runs it.

**Measured (2026-12-07).**

- `./clicktest run`, 12 of 12 Click tests passed on both the Azure Target (`ssh://`) and the hosted Windows runner (`local`), with the same Evidence file list as the bash engine.
- On the Target, a run took 45 s against 56 s for the bash engine.
- `clicktest restore` with a forced reboot: 51 s from the reboot command to a passing Readiness check. The screen resolution (1280x1024) survived the reboot.
- Size, bash and PowerShell: the old engine was 2,440 lines of code (`clicktest`, `lib/clicktest/`, the explore scripts, `set-resolution`) and 2,388 lines of tests. The new one is 1,751 lines of code and 1,166 lines of tests.

**What this replaces.** In ADR 0003, the templates sent per step and the bash `local` path; the scheduled task and `git archive` stay. In ADR 0007, "`ssh://` mode only" for the lock; the lock file, the stale takeover and the per-run folders stay. In ADR 0009, the four explore scripts, now `clicktest explore`.

**Considered options**

- **Keep bash, with the PowerShell templates.** It worked, but the two modes kept drifting apart, every value crossed a quoting boundary, and the templates could not be unit-tested on their own.
- **PowerShell 7 (`pwsh`) only.** Nicer syntax, but it is not on a fresh Windows machine or every Target. Windows PowerShell 5.1 is. The engine is kept to 5.1 syntax; its unit tests also run under `pwsh` on Linux in `checks.yml`.
- **Pester for the engine's unit tests.** It would need installing on the Target and the runner. A 32-line assert helper (`tests/clicktest/win_assert.ps1`) does what the tests need.
