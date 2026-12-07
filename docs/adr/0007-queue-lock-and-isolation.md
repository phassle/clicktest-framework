# Queue/lock and isolation across several agents on one Target

> **2026-12-07:** [ADR 0015](0015-one-powershell-engine.md) replaces "`ssh://` mode only": every run takes the lock, `local` too, and the PowerShell engine takes it. The lock record, the stale takeover and the per-run folders stay.

**Context.** Spec issue #40 ("Several agents on one Target") and ticket #33's decision require
`clicktest run` (`ssh://` mode) to let two agents point at the same Target at once without
disturbing each other's Click test, even though a Desktop session has one mouse and one keyboard
focus. Ticket #33 decided the shape (lock covers only the test step; a waiting run prints the
holder and gives up after a configurable wait; a stale lock is taken over; per-run folders with a
24-hour cleanup; `clicktest restore` refuses while a lock is held) but left one question open for
ticket #50 to measure: **does a build overlapping another run's test step disturb it?** -- fetching
and building happen outside the lock by design, so this is not hypothetical; it happens on every
pair of runs that start close together.

**Decision.** Built exactly to ticket #33's shape (`lib/clicktest/lock.sh`, `lib/clicktest/
lock_acquire.ps1`, `lib/clicktest/lock_release.ps1`, `lib/clicktest/run_cleanup.ps1`, and the
reordering of `_run_ssh_mode` in `lib/clicktest/run.sh`):

- The lock (`C:/clicktest/lock.txt`, a plain `KEY=value` record: `RUN_ID`, `CALLER`,
  `START_EPOCH`, `TIMEOUT_SECONDS`) is acquired atomically (`[System.IO.File]::Open(...,
  CreateNew, ...)`, the Windows equivalent of `O_CREAT|O_EXCL`) right after the build succeeds,
  and released as soon as the test step ends -- fetching and building run outside it, and can
  overlap another run's test step.
- A run that finds the lock held prints who holds it (`user@host`, since when) the moment it
  starts waiting, and again every 30 seconds, polling every 5 seconds. It gives up after 15
  minutes by default (exit 6); `--wait <minutes>` overrides that.
- A lock older than its own recorded timeout plus 2 minutes is stale: the waiting run ends the
  stale run's scheduled task and processes, force-removes its lock, and retries.
- The Readiness check runs *after* the lock is taken, so it never judges a desktop another run is
  using.
- Each run gets its own folder (`C:/clicktest/runs/<run-id>`); folders older than 24 hours are
  deleted at the start of a run, except whoever currently holds the lock.
- `clicktest restore` refuses while a live lock is held, naming the holder; `--force` overrides it.
- `local` mode takes no lock at all -- its caller already owns the machine (`_run_local_mode`'s own
  body never calls anything in `lock.sh`).

**Why.** This is ticket #33's own decision, built as specified; this ticket's job was to build it
and settle the one question ticket #33 left open.

**Measured here (ticket #50, against the real Target `vm-appqapoc-01`, 2026-12-03).**

| Open point | Answer |
|---|---|
| Does a build overlapping another run's test step disturb it? | **No.** Two runs were started from two separate, clean, pushed worktrees against the same real Target, timed so the second run's build step ran while the first run's lock was held for its test step (see the transcript below). Both passed: 8/8 Click tests green in each, the full Evidence (screenshots, TRX, logs) intact in each run's own folder, and the Target left clean afterward (no lock file, no leftover run folder, no leftover scheduled task). Each run's own `C:/clicktest/runs/<run-id>` folder (code, `bin`/`obj`, build output) is where a build's files live, entirely separate from the other run's folder and from the Desktop session the test step uses, so a build has nothing to contend with in the other run's test -- not a shared file, not the Desktop session, not even (per the timing below) meaningfully contended CPU. |

**The clean two-simultaneous-runs demo, in full.** Two worktrees of this same branch (commit
`1764c1a`), both clean and pushed, run from the same machine at the same time:

```
=== 2026-12-03T01:30:56Z Starting Run A ===
Run 20261203T013056Z-1764c1a-0q6s: target ssh://agent@vm-appqapoc-01, commit 1764c1a.
=== 2026-12-03T01:31:09Z Run A's build finished after 12s; starting Run B now,
    so Run B's build overlaps Run A's test step ===
Run 20261203T013109Z-1764c1a-dr7v: target ssh://agent@vm-appqapoc-01, commit 1764c1a.
Target busy: held by perhassle@ai-server-01 (run 20261203T013056Z-1764c1a-0q6s)
    since 2026-12-03T01:31:09Z. Waiting...
=== 2026-12-03T01:31:57Z Run A exited: 0 ===
=== 2026-12-03T01:32:18Z Run B exited: 0 ===
```

Run B's own build (triggered right as Run A's build finished and Run A was about to acquire the
lock) ran entirely within Run A's test-step window (01:31:09 to 01:31:57), confirmed by Run B's
very first action after its own build being the lock-contention message above, naming Run A's
caller and run id exactly, timestamped to the second. Both runs' Evidence: `test-results.trx` and
`output.log` in each show `Passed! - Failed: 0, Passed: 8, Skipped: 0, Total: 8`; both `exit-code`
files read `exit-code: 0`.

**What the build also showed, beyond the one open point**

- **The build step had no timeout of its own at all, before this ticket.** Found live while first
  attempting this same demo: a stuck build (unrelated to anything built here -- a local SSH-side
  issue on the Mac this ticket was built on) hung one run's `ssh_exec_script` call indefinitely,
  with nothing to time it out, unlike the test step. Fixed in this ticket (`lib/clicktest/
  run_build.ps1`, `build_timed_out` in `run.sh`): the build is now given the same budget as the
  run's own `--timeout`, each phase (restore, then build) tracked with a `Stopwatch`, and a phase
  that runs over it is killed by its *process tree* (`taskkill /T /F`, not `Stop-Process`, which
  would leave MSBuild/VBCSCompiler children running). This maps to exit 4, the same code the test
  step's own timeout already used.
- **`Start-Process -PassThru` combined with `-RedirectStandardOutput`/`-RedirectStandardError`
  reported an empty `.ExitCode`, even once the process had plainly finished** (confirmed by
  `.HasExited` and by its full, successful output already sitting in the redirected file) --
  measured live, this made the build step's first implementation call every build a timeout,
  including fast, successful ones. Fixed by starting each phase with the raw .NET
  `[System.Diagnostics.Process]::Start()` instead of the `Start-Process` cmdlet, with `cmd.exe`
  doing the output redirection at the shell level (`> file 2>&1`) rather than through PowerShell's
  own stream-redirection plumbing.
- **`Set-Location` does not change the working directory a directly-started `.NET` process
  inherits.** Found live immediately after the fix above: `Set-Location` only moves PowerShell's
  own current provider location; `[Environment]::CurrentDirectory` -- what `[System.Diagnostics.
  Process]::Start()` actually hands a child process when `ProcessStartInfo.WorkingDirectory` is
  left unset -- stayed the SSH session's own home directory. `dotnet restore`/`dotnet build` then
  looked for the solution file in the wrong place and failed outright (`MSB1009`). Fixed by
  setting `WorkingDirectory` explicitly on the `ProcessStartInfo`.
- **The build-timeout sentinel's own exit code did not always propagate through the SSH/PowerShell
  invocation path measured here** -- confirmed live with a deliberately tiny timeout against a real
  `dotnet restore`: the kill worked correctly (MSBuild's own worker nodes reported "exited
  prematurely", and no `dotnet`/`MSBuild`/`VBCSCompiler` process remained afterward), the marker
  text was printed, but the exit code the `ssh` command itself reported was `1`, not the sentinel
  `124`. This is exactly why `build_timed_out` (`run.sh`) checks the marker text in the build's
  output *in addition to* the sentinel exit code, rather than either signal alone: the marker
  check caught this correctly when the exit code did not come through as expected.
- **A build never shows a window, on the interactive Desktop session or otherwise**
  (`ProcessStartInfo.CreateNoWindow`), by deliberate choice: the whole point of this ticket is that
  a build running outside the lock must never disturb the Desktop session another run's Click test
  may be using at that same moment, and an unexpected window stealing focus would be exactly that
  kind of disturbance, even if the build itself never touches a shared file.

**Considered options**

- **Widen the lock to cover the build too**, so a build can never run at the same time as another
  run's test step: rejected. Ticket #33 already decided against this ("fetching and building
  happen first, with no lock held, so they can overlap"), and the measurement above confirms the
  decision was sound -- nothing about an overlapping build disturbed the other run's test, so
  widening the lock would only cost time (serializing work that does not need to be serialized)
  for no correctness benefit.
- **A separate `--build-timeout` flag**, distinct from `--timeout`: rejected for this ticket.
  `docs/flaky-click-test-policy.md` already documents `--timeout` as bounding "the whole run";
  reusing the one existing flag for both the build and the test step keeps that true without a new
  knob, and nothing in ticket #50's acceptance criteria asked for the two budgets to differ.
- **Fair ordering in the queue** (e.g. first-come-first-served among several waiting runs):
  ticket #33 explicitly decided against this, and ticket #50 does not revisit it -- any waiting run
  takes the lock the moment it manages to create the file, whichever run that happens to be.

**Consequences.** A build and another run's test step can run at the same moment on the same
Target with no special handling beyond what already existed (separate per-run folders, no shared
state between a build and the Desktop session) -- confirmed, not merely assumed. The build step
gaining its own timeout (and two bugs found and fixed while proving it live, above) is a direct,
unplanned result of measuring this question for real rather than reasoning about it from the code
alone; see `docs/known-limitations.md` for what remains unit-tested only (the 24-hour cleanup and
`clicktest restore`'s refusal, neither of which this ticket was able to produce live without either
waiting a day or touching the Target in a way it was told not to -- see that document for why).
