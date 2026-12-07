# The Run command

`clicktest` builds the code and runs the Click tests on a Target, in both loops. It has four subcommands:

```
clicktest check   [--target <address>]
clicktest run     [--target <address>] [--timeout <seconds>] [--wait <minutes>] [--spec <n>]
clicktest restore [--target <ssh://...>] [--wait <minutes>] [--force]
clicktest explore start [--target <address>] [-- <app arguments...>]
clicktest explore <stop|screenshot|tree|act> [options]
```

## Naming the Target

The Target is `local` or `ssh://user@host[:port]`. It comes from `--target`, else from the `CLICKTEST_TARGET` environment variable; the flag wins when both are set. There is no default and no file names it: the outer loop workflow passes `--target local`.

```bash
export CLICKTEST_TARGET=ssh://agent@your-target-host
./clicktest run
```

## The two modes

| | `local` | `ssh://user@host[:port]` |
|---|---|---|
| Code that is tested | The checkout as it is, uncommitted changes included | The current commit, sent with `git archive` |
| Preconditions | A Windows machine with .NET and git, logged in to a desktop | The commit is pushed and the working tree is clean |
| Where the engine runs | In the checkout, on this machine | Inside the sent commit, on the Target |
| Evidence | Written to `evidence/<run-id>/` | Written on the Target, copied back to `evidence/<run-id>/`, then the run's folder there is removed |

Both modes run the same engine (`lib/clicktest/win/`), the same steps, the same test filter, and leave the same Evidence. A reviewer cannot tell a pull request's run (outer loop, `local`) from a developer's run (inner loop, `ssh://`).

**The engine decides how to reach the Desktop session.** It looks at its own Windows session. Session 0 is an SSH session with no desktop, so the test step runs through a scheduled task (`clicktest-<run-id>`) that runs in the logged-in user's desktop. Any other session is a desktop already, so the test step runs directly. The build needs no desktop and always runs directly.

**Every run takes the lock, `local` too.** A Desktop session has one mouse and one keyboard focus.

## The steps of a run

1. Remove run folders older than 24 hours (never the current run's, never the lock holder's).
2. Build: `dotnet restore` and `dotnet build --configuration Release`. No lock is held, so it can overlap another run's tests.
3. Take the lock (see "The queue").
4. Run the Readiness check. It runs after the lock, so it never judges a desktop another run is using. It checks that the Desktop session is active, the screen is at least 1024x768, .NET and git are installed, and no Windows setup screen covers the desktop. A setup screen is `WWAHost.exe -ServerName:App.wwa` running in any session but 0, such as "Choose privacy settings for your device". The check reads it from the process list, so it finds it from an SSH shell in session 0 too. Click tests pass under such a screen, but every screenshot shows it. Click through it once; the policy `DisablePrivacyExperience` (set by `infra/azure/bootstrap.ps1`) keeps the privacy screen from coming back.
5. Test: `dotnet test` on the Click test project, with the filter from `clicktest.config`.
6. Release the lock and collect the Evidence.
7. On the caller, with `--spec <n>`: write the evidence page (see "Evidence").
8. Print `Evidence: evidence/<run-id>` and exit.

`--timeout` (seconds, default 600) bounds the build and the test step separately. A step that runs over is killed with its whole process tree; on the test step a screenshot of the desktop is taken first, and what the tests wrote so far is kept.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Every Click test passed |
| 1 | At least one Click test failed |
| 2 | The build failed |
| 3 | The Target is not ready or cannot be reached, or a step ended without an exit code |
| 4 | Timeout: the build or the test step ran over `--timeout` |
| 5 | A wrong call: no Target, a malformed address, `--timeout` or `--wait`, a missing `clicktest.config` value, or (`ssh://`) an unpushed commit or a dirty working tree |
| 6 | The Target is busy: another run held the lock for longer than `--wait` |

The last line of a run is `Evidence: evidence/<run-id>`, for every exit code but 5. When a run is not ready, `not-ready.txt` in the Evidence says why and what to do.

## The queue

Several agents can point `clicktest run` at one Target. Only the test step is serialized.

- **The lock** is the file `C:/clicktest/lock.txt`. It records the run id, the caller (`user@host`), the start time and the run's timeout.
- **A run that finds it held waits**, and names the holder when it starts waiting and every 30 seconds. It gives up after `--wait` minutes (default 15) with exit 6.
- **A stale lock is taken over.** A lock older than its own timeout plus two minutes belongs to a dead run: the waiting run ends that run's scheduled task and processes, and takes the lock.
- **Each run has its own folder**, `C:/clicktest/runs/<run-id>`, so overlapping runs never share files.
- **Ctrl-C on the caller** ends the run on the Target too, and releases its lock.

## The Restore command

`clicktest restore --target ssh://user@host` makes a Target ready again:

1. If a live lock is held, refuse with exit 6, naming the holder. `--force` overrides this; an agent should never pass it on its own.
2. Run the Readiness check. A ready Target is left alone (exit 0).
3. A reboot fixes one reason only: the Desktop session is not there (disconnected, or no session at all). Auto-logon brings it back. For every other reason (a Windows setup screen, a resolution that is too small, no .NET or git, a session state that `quser` cannot read) a reboot does not help. With only such reasons, restore prints them with their fixes and exits 3 at once, without a reboot.
4. Otherwise, reboot the Target.
5. Wait for SSH to go away (at most 2 minutes), then run the Readiness check every 15 seconds until it passes, up to `--wait` minutes (default 10). If the Desktop session is back but a reason a reboot does not fix is left, stop at once: print what is still not ready and exit 3.

On the Azure Target, with its Desktop session disconnected, the reboot took 51 seconds from the command to a passing Readiness check, and the screen resolution survived it.

| Code | Meaning |
|---|---|
| 0 | The Target is ready (it was already, or it is after the reboot) |
| 3 | The Target cannot be reached, is not ready for a reason a reboot does not fix, or is still not ready after `--wait` minutes; the reasons are printed |
| 5 | A wrong call: a malformed address, or `--target local` (a reboot of the machine you are on) |
| 6 | The Target is busy and `--force` was not given |

A disconnected Remote Desktop session cannot be moved back to the console from an SSH shell; a reboot with auto-logon is the one fix that works, so restore does nothing else.

## Explore

`clicktest explore` drives the running app by hand, to find `AutomationId`s before writing a Click test. The `click-test` skill describes how to use it.

```bash
./clicktest explore start --target ssh://agent@your-target-host   # the app gets CLICKTEST_APP_ARGS
./clicktest explore screenshot            # writes explore-screenshot.png
./clicktest explore tree                  # writes explore-tree.txt
./clicktest explore act --id SearchTextBox --action type --text 'Anna'
./clicktest explore act --id SearchTextBox --action read
./clicktest explore stop
```

- `start` sends the working tree, uncommitted changes included, builds it and launches the app in the Desktop session, with the source root as its working directory. It records the session in `.clicktest-explore/state`, so the other actions need no `--target`.
- The app's arguments: everything after `--`, passed as it is (spaces, quotes and empty arguments survive); without `--`, `CLICKTEST_APP_ARGS` from `clicktest.config`. `--` with nothing after it starts the app with no arguments. For example, the front desk app on another date:

  ```bash
  ./clicktest explore start -- --database copy:fixtures/front-desk/front-desk.db --today 2026-06-01
  ```

- `copy:<path>`, an argument that is exactly that, with `<path>` relative to the repo root, becomes the path of a copy of the file made for the session, so the app can write to it without changing the checked-in file. `start` prints `Copy: <path>` and records it in the state file; `stop` removes it. A file that is not there stops `start` with exit 5 before anything is built.
- `act --action` is `click`, `type` or `read`. `--text ''` clears a field.
- `stop` closes the app and removes the session's folder, copies included.
- Explore takes no lock: do not explore a Target while a run is using it.

## Evidence

Every run leaves its Evidence in the caller's checkout, under `evidence/<run-id>/` (gitignored). The run id is the UTC start time, the short commit hash (`nogit` without git history) and four random characters, for example `20261207T101500Z-6c57b30-a3f9`.

Only the latest run is kept. At the start of `clicktest run`, in both modes, the caller's side removes the earlier runs' folders from `evidence/`, so nobody reads an older run's screenshots by mistake. It removes only folders whose name is a run id; any other file or folder in `evidence/` stays. A wrong call (exit 5 before the run starts) removes nothing. Two runs from the same checkout at the same time would clear each other's Evidence: run them from separate checkouts.

```
evidence/<run-id>/
  build-output.log      the restore and build output
  output.log            the test output
  exit-code             "exit-code: <n>", the code the run exited with
  test-results.trx      the TRX test report
  <test name>.png       the app at the end of the test, pass or fail
  <test name>.tree.txt  the UI Automation tree, only when the test failed
  timeout.png           the desktop, only when the test step timed out
  not-ready.txt         why the Target was not ready, only on exit 3
  evidence.html         the evidence page, only with --spec and a test report
```

**The evidence page.** `evidence.html` shows each Scenario of the Spec with its Given/When/Then, its result and its screenshot, in one file. `--spec <n>` names the Spec by its issue number. After the run, the caller's side runs `PrComment --spec <n> --page-only` (with `gh` and `dotnet` on the caller) and prints `Evidence page: evidence/<run-id>/evidence.html` above the Evidence line. Without `--spec`, when the run left no test report, or when `gh` or `dotnet` cannot write the page, it prints one line instead, `No evidence page: <why>`, and the exit code stays the one the Click tests gave. The Outer loop passes no `--spec`: its workflow writes the page from the pull request. See [ADR 0014](adr/0014-evidence-page-and-evidence-branch.md).

```bash
./clicktest run --target ssh://agent@your-target-host --spec 40
```

The test project writes the per-test files itself (`tests/FrontDesk.ClickTests/Shared/ClickTestBase.cs`), into the folder named by `CLICKTEST_EVIDENCE_DIR`, which the engine sets. vstest sometimes moves an attachment into its own `<machine>_<id>/In/<guid>/` folder; the engine keeps that folder too, so a screenshot can appear twice.

## clicktest.config

What a run builds and tests is named in `clicktest.config`, in the repo root:

| Variable | What it names | In this repo |
|---|---|---|
| `CLICKTEST_SOLUTION` | what the build restores and builds: a `.sln` or one `.csproj` | `FrontDesk.sln` |
| `CLICKTEST_PROJECT` | the Click test project the test step runs | `tests/FrontDesk.ClickTests/FrontDesk.ClickTests.csproj` |
| `CLICKTEST_FILTER` | the `dotnet test --filter` | `FullyQualifiedName~FrontDesk.ClickTests` |
| `CLICKTEST_APP_EXE` | the built app, for `explore start` to launch | `src/FrontDesk/bin/Release/net10.0-windows/FrontDesk.exe` |
| `CLICKTEST_APP_ARGS` | optional: the arguments `explore start` gives the app when none follow `--` | `--database copy:fixtures/front-desk/front-desk.db --today 2026-01-15` |

In `CLICKTEST_APP_ARGS`, whitespace separates the arguments; double quotes group a value with spaces (`--title "two words"`), and `""` is an empty argument. There is no escape character, so a value cannot hold a double quote: pass such a value after `--` instead.

An environment variable of the same name wins over the file, for one run. `CLICKTEST_CONFIG` names another file to read instead. For example, an app with its Click tests in `tests/Other.ClickTests` (see `docs/tutorial.md`, Part 7):

```bash
CLICKTEST_SOLUTION=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_PROJECT=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_FILTER='FullyQualifiedName~Other.ClickTests' \
./clicktest run --target ssh://agent@vm-appqapoc-01
```

The file never names the Target.

## How it is built

The engine is Windows PowerShell 5.1, on the machine that runs the tests, and it travels with the commit. The bash side is a thin client: it parses the call, sends the code, starts the engine over SSH (or directly for `local`) and copies the Evidence back. See [ADR 0015](adr/0015-one-powershell-engine.md).

```
clicktest                    the entry: usage, arguments, dispatch (bash)
clicktest.config             what to build and test
lib/clicktest/client.sh      the caller's side: Target address, preconditions, send, fetch, evidence page, reboot-and-wait (bash)
lib/clicktest/win/
  Clicktest.ps1              the engine's entry: one command per call
  Config.ps1                 reads clicktest.config
  Readiness.ps1              the Readiness check
  Desktop.ps1                runs a step in the Desktop session, with a timeout; screenshots; resolution
  Lock.ps1                   the queue: lock, wait, stale takeover, old run folders
  Run.ps1                    the steps of a run, Evidence, exit codes
  Restore.ps1                restore's check before the reboot
  Explore.ps1                explore's actions
```

`infra/azure/set-resolution.sh` uses the same engine: it sends `lib/clicktest/win/` and runs its `set-resolution`.

The unit tests are `tests/clicktest/*_test.sh` (the client, under bash) and `tests/clicktest/win_*_test.ps1` (the engine, under Windows PowerShell 5.1 in the outer loop workflow, and under PowerShell 7 in `tests/run.sh`).

## Try it

From a Mac, against a Target reachable over SSH:

```bash
export CLICKTEST_TARGET=ssh://agent@your-target-host
./clicktest check
./clicktest run
```

On a Windows machine, against the checkout you are in (what the outer loop workflow runs):

```bash
./clicktest run --target local
```

See `docs/flaky-click-test-policy.md` for how a Click test waits and why a failed one is never retried, and `docs/known-limitations.md` for what is not proven yet.
