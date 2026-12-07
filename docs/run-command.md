# The Run command

`clicktest run` is the one command that builds the code and runs the Click tests, in both loops (Spec #40, "The Run command"; decided in [ticket #27](https://github.com/phassle/App-QA-POC/issues/27); built in [ticket #43](https://github.com/phassle/App-QA-POC/issues/43) for `ssh://` mode, [ticket #45](https://github.com/phassle/App-QA-POC/issues/45) for `local` mode, and [ticket #50](https://github.com/phassle/App-QA-POC/issues/50) for the queue/lock across several agents on one Target).

```
clicktest run [--target <local|ssh://user@host[:port]>] [--timeout <seconds>] [--wait <minutes>]
```

## Naming the Target

The Target comes from `--target`, falling back to the `CLICKTEST_TARGET` environment variable. The parameter wins when both are set. No configuration file names the Target, and there is no default: the outer loop workflow always passes `--target local` explicitly.

```bash
export CLICKTEST_TARGET=ssh://agent@your-target-host
clicktest run
```

## The two modes

| | `local` | `ssh://user@host[:port]` |
|---|---|---|
| Code that is tested | The caller's checkout as it is, uncommitted changes included | The caller's current commit, fetched on the Target |
| Preconditions | None | The commit must be pushed, the working tree must be clean |
| Desktop session | The caller is already in one, so no scheduled task | Reached through a scheduled task created for the run |
| How the build and test run | Directly: `dotnet restore`/`dotnet build`/`dotnet test` in the caller's own checkout | Over SSH: the commit is sent with `git archive`, built over a plain SSH command, then tested through the scheduled task (see [ADR 0003](adr/0003-run-over-ssh.md)) |
| Evidence | Written straight to `evidence/<run-id>/` | Written to a per-run folder on the Target, then copied back to `evidence/<run-id>/` |

Both modes run the same test files, the same test filter (only the Click tests; the unit tests need no Desktop session and are not part of this seam — see the Spec's "Testing Decisions"), and leave Evidence in the same shape, so a reviewer reading the Evidence from a pull request (outer loop, `local`) cannot tell it apart from a developer's own run (inner loop, `ssh://`).

`local` mode is for a Windows machine only: the caller must already be on the Target, in a Desktop session, with .NET and git installed. It is what the outer loop workflow uses on GitHub's hosted Windows runner, and what a developer on a Windows PC uses to test their own machine.

## What it returns

| Exit code | Meaning |
|---|---|
| 0 | Every Click test passed |
| 1 | At least one Click test failed |
| 2 | The build failed |
| 3 | The Target is not ready or cannot be reached (`ssh://` mode only; `local` mode has no probe of its own to fail) |
| 4 | Timeout -- the test step, or (`ssh://` only) the build step |
| 5 | The call is wrong: no Target given, a malformed address, a malformed `--timeout` or `--wait`, or (`ssh://` only) an unpushed commit or a dirty working tree |
| 6 | The Target is busy (`ssh://` only): another run holds the lock and this one gave up waiting |

The last line of output is always `Evidence: evidence/<run-id>`, for every exit code except 5 (no run started). `--timeout` overrides the 10-minute default, in seconds, and bounds the build step and the test step independently (`ssh://` mode: a build that runs over it is killed the same way a stuck test is, see "The queue" below). `--wait` overrides how long a run waits for a busy Target before giving up with exit 6, in minutes (default 15; `ssh://` mode only, ignored in `local` mode).

## The queue (`ssh://` mode only; ticket #50)

Two agents can point `clicktest run` at the same Target at once: a Desktop session has one mouse and one keyboard focus, so only the test step is serialized, not the whole run.

- **The lock covers only the test step.** Fetching the commit and building it happen first, with no lock held, so they can overlap another run's test step -- see [ADR 0007](adr/0007-queue-lock-and-isolation.md) for what was measured live. The lock is acquired right after the build succeeds, held until the test step ends, then released; the Readiness check runs *after* the lock is taken, so a check never judges a desktop another run is using.
- **A run that finds the lock held waits for it**, printing who holds it (`user@host`, when they started) as soon as it starts waiting, and again every 30 seconds. It gives up after 15 minutes by default (exit 6); `--wait <minutes>` overrides that.
- **A stale lock is taken over.** A lock older than its own recorded timeout plus two minutes is treated as a dead run: the waiting run ends that run's scheduled task and processes, takes the lock, and proceeds.
- **Each run gets its own folder** on the Target (`C:/clicktest/runs/<run-id>`), so two runs never collide on files, even while overlapping. At the start of every run, folders older than 24 hours are deleted, except whoever currently holds the lock (if anyone) -- so an old run is cleaned up without ever deleting a run still in progress.
- **`clicktest restore --target <target>` refuses while a lock is held**, naming the holder, rather than risking a reboot or session move out from under a run in progress. `--force` overrides it.

## The Restore command

`clicktest restore --target <ssh://user@host[:port]>` moves a disconnected Remote Desktop session back onto the console, re-runs the Readiness check, and reboots the Target only if it still fails ([ticket #26](https://github.com/phassle/App-QA-POC/issues/26); built in [ticket #44](https://github.com/phassle/App-QA-POC/issues/44)). `--force` overrides the queue refusal below; an agent should never pass it on its own.

| Exit code | Meaning |
|---|---|
| 0 | The Target is now ready (it was already ready, or moving the session to the console fixed it) |
| 3 | The Target could not be reached, or is still not ready after a reboot was issued (the reboot drops the SSH connection, so readiness cannot be confirmed synchronously -- run `clicktest check` again once the Target is back) |
| 5 | The call itself is wrong: a malformed address, or `--target local` (a local session has no Remote Desktop session to restore) |
| 6 | The Target is busy: a live lock is held and `--force` was not given |

## Evidence

Every run, in both modes, leaves its Evidence in the caller's own checkout under `evidence/<run-id>/`. The folder is gitignored. The run id is the UTC start time, the short commit hash (or `nogit` in `local` mode when the checkout is not a git repository) and four random characters, e.g. `20261202T101500Z-6c57b30-a3f9`.

```
evidence/<run-id>/
  build-output.log     the restore/build output
  output.log           the test output
  exit-code            "exit-code: <n>", the same number clicktest run exited with
  test-results.trx     the TRX test report
  <test name>.png      the app at the end of the test, pass or fail
  <test name>.tree.txt the UI Automation tree, only when the test failed
  timeout.png          the desktop, only on a test-step timeout (exit 4; a build-step timeout has no Desktop session to screenshot)
```

The test project writes the per-test files itself (`tests/FrontDesk.ClickTests/Shared/ClickTestBase.cs`): it learns the folder from the `CLICKTEST_EVIDENCE_DIR` environment variable, which `clicktest run` sets, so the capture is identical in both modes.

**In practice, the screenshot and the tree dump can also show up a second time, nested.** vstest's own TRX attachment handling (`TestContext.AddTestAttachment`) sometimes relocates the file it is handed into its own results-directory attachment folder (observed live on the hosted runner while building ticket #45; not always, and not reproduced the same way twice against the Target). `clicktest run` never discards whatever lands there: both modes copy that folder back under `evidence/<run-id>/` as well, so the files named above are always present, sometimes alongside a `<machine-name>_<run-id>/In/<guid>/...` folder holding a second copy of the same screenshot or tree dump. Harmless, just not perfectly flat; see `docs/known-limitations.md`.

## Another app's Click tests

What `clicktest run` builds and tests is named in `clicktest.config`, in the repo root. In this repo it names the front desk app:

| Variable | What it names | In this repo |
|---|---|---|
| `CLICKTEST_SOLUTION` | what the build step restores and builds: a `.sln` or one `.csproj` | `FrontDesk.sln` |
| `CLICKTEST_PROJECT` | the Click test project the test step runs | `tests/FrontDesk.ClickTests/FrontDesk.ClickTests.csproj` |
| `CLICKTEST_FILTER` | the `dotnet test --filter` | `FullyQualifiedName~FrontDesk.ClickTests` |
| `CLICKTEST_APP_EXE` | the built app, for the explore scripts to launch | `src/FrontDesk/bin/Release/net8.0-windows/FrontDesk.exe` |

To use the Run command for another app, change those lines. An environment variable of the same name wins over the file, which is handy for a single run. For example, an app with its Click tests in `tests/Other.ClickTests` (see `docs/tutorial.md`, Part 7):

```bash
CLICKTEST_SOLUTION=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_PROJECT=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_FILTER='FullyQualifiedName~Other.ClickTests' \
./clicktest run --target ssh://agent@vm-appqapoc-01
```

The file never names the Target: that still comes only from `--target` or `CLICKTEST_TARGET`.

## The PowerShell engine (not the default yet)

`check`, `run`, `restore` and `explore` also exist on a PowerShell engine, `lib/clicktest/win/`, selected with `CLICKTEST_ENGINE=ps`. With the variable unset, `clicktest` uses the bash engine described above, and the click-test skill's explore scripts work as before.

```bash
CLICKTEST_ENGINE=ps ./clicktest run --target ssh://agent@vm-appqapoc-01
```

The same engine runs in both modes: `local` runs it in the checkout, `ssh://` sends it to the Target inside the pushed commit. It keeps the exit codes, the Evidence layout, `--timeout` and `--wait`. It differs in four ways: it takes the lock in `local` mode too, it runs the Readiness check in both modes, the build has a time limit in both modes, and a timeout keeps what the tests wrote so far.

`restore` on the engine does not try `tscon`, which never reconnects a session over SSH. When the Target is not ready, it reboots it and waits for it to come back ready: first for SSH to go away, then for the Readiness check to pass, up to `--wait` minutes (10 by default). Ready in time is exit 0; otherwise exit 3 with the reasons. A ready Target is left alone, and a live lock still refuses with exit 6 unless `--force`.

`explore` is what the skill's explore scripts do, as one subcommand. With `CLICKTEST_ENGINE=ps` those scripts hand over to it:

```bash
CLICKTEST_ENGINE=ps ./clicktest explore start --target ssh://agent@vm-appqapoc-01 \
  --database fixtures/front-desk/front-desk.db --today 2026-01-15
CLICKTEST_ENGINE=ps ./clicktest explore screenshot            # explore-screenshot.png
CLICKTEST_ENGINE=ps ./clicktest explore tree                  # explore-tree.txt
CLICKTEST_ENGINE=ps ./clicktest explore act --id SearchTextBox --action type --text ''
CLICKTEST_ENGINE=ps ./clicktest explore stop
```

`start` sends the working tree, uncommitted changes included. `act --action type --text ''` clears a field. `stop` takes no options: it stops what `start` recorded. Like the scripts, `explore` takes no lock.

`infra/azure/set-resolution.sh` uses the engine too: it sends it and runs its `set-resolution`.

## Try it

From a Mac, against a Target reachable over SSH:

```bash
export CLICKTEST_TARGET=ssh://agent@your-target-host
./clicktest run
```

On a Windows machine, against the checkout you are standing in (what the outer loop workflow also runs):

```bash
./clicktest run --target local
```

See `docs/flaky-click-test-policy.md` for how a Click test waits and why a failed one is never retried, and `docs/known-limitations.md` for what is not proven yet.
