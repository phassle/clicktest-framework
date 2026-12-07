# Run command over SSH: scheduled task as the start mechanism, git archive as the fetch

> **2026-12-07:** [ADR 0015](0015-one-powershell-engine.md) replaces how the steps are sent (a PowerShell template per step, and a separate bash path for `local`) and restore's move to the console: restore is now check, reboot, wait. The scheduled task into the Desktop session and `git archive` stay.

**Context.** `clicktest run` (ticket #43) needs to build a caller's commit on the Windows
Target and run the Click test inside its Desktop session, from a plain SSH command. Two
open points from the Spec's build order could only be settled by building this: whether a
scheduled task reaches the Desktop session reliably and without elevation (decided in
[ticket #26](https://github.com/phassle/clicktest-framework/issues/26)), and whether SSH agent
forwarding works for the fetch (decided in
[ticket #27](https://github.com/phassle/clicktest-framework/issues/27)).

**Decision.** The test step runs through a per-run scheduled task created with the
`InteractiveToken` logon type (`schtasks ... /it`, "run only when user is logged on"), no
`/RL` and no `/RU`, triggered on demand (`schtasks /run`) rather than waiting for its `/st`
time. The build step runs as a plain SSH command (no Desktop session needed). The commit is
sent with `git archive --format=tar | ssh ... "tar -xf -"` — the Spec's named fallback — used
unconditionally, not as a runtime fallback behind a forwarding attempt.

**Why.** A scheduled task is the Spec's chosen mechanism (ticket #26); `PsExec -i` is its
named fallback only. `git archive` over SSH needs no agent, no key on the Target and no
GitHub reachability from the Target at all, which keeps the Target free of any credential.

**Measured here (ticket #43, against the real Target `vm-appqapoc-01`, 2026-12-02).**

| Open point | Answer |
|---|---|
| Is the scheduled task reliable and unelevated? | **Yes.** `schtasks /create ... /it /f` with no `/RL` and no `/RU` creates a task whose queried Logon Mode is "Interactive only" and whose XML has no `RunLevel` element (the default, least-privilege level). Triggered with `schtasks /run`, it reached the auto-logon Desktop session and ran the real FlaUI Click test, which needs a visible, unlocked desktop — confirmed by the test actually passing against the live app window, not merely by the task's own reported exit code. Exercised across many runs during this ticket's build (green, red, build-failure and timeout cases) with no failure tied to the task mechanism itself. |
| Does SSH agent forwarding work for the fetch? | **No, not in the environment this was built in.** `ssh-add -l` reports "Could not open a connection to your authentication agent" (no agent is running on this Mac), and `ssh -T git@github.com` returns "Permission denied (publickey)" — this Mac's default key is not an authorized key for this private repo's GitHub account. Agent forwarding therefore cannot be verified working here, so the Spec's named fallback was adopted directly: `git archive --format=tar HEAD \| ssh user@host "tar -xf - -C <dir>"`. Confirmed live: Windows ships `tar.exe` (bsdtar) since Windows 10 1803, the Target's default PowerShell-over-SSH shell passes the piped binary tar stream through to the native `tar.exe` uncorrupted, and the extracted checkout built and ran correctly every time. |

**What the build also showed, beyond the Spec's two open points**

- **Only a task running inside the Desktop session can take a screenshot of it.** The SSH
  session itself runs outside that session (Session 0 isolation; see
  `docs/research/desktop-session-over-ssh.md`), so a timeout's screenshot is captured by its
  own short-lived scheduled task (same `/it` mechanism), not by a plain SSH command. Measured
  as a 1024×768 PNG written in well under a second.
- **On a timeout, kill the process tree *before* ending the task, not after.** `schtasks /end`
  kills only the task's own directly-launched process (the PowerShell host running the test
  wrapper), not its `dotnet`/`testhost` descendants. Ending the task first was tried and
  measured live: it let `taskkill /PID <pid> /T /F` run against an already-dead parent, which
  silently failed to reach the grandchildren, so a hung `dotnet`/`testhost` pair outlived the
  "killed" run by minutes (orphaned, consuming no CPU intentionally but still present).
  Killing the still-live tree first, then ending/deleting the task, does not have that race;
  confirmed live with no survivors and no leftover scheduled task.
- **`*> file` writes PowerShell's default UTF-16LE encoding.** The test wrapper's output log
  was unreadable to plain text tools until piped through `Out-File -Encoding utf8` instead.
- **No credential of any kind is stored on the Target.** The Target never sees a GitHub token,
  SSH key or password; `git archive` needs none of them, since the content is pushed from the
  Mac side and only extracted on the Target.

**Considered options**

- `PsExec -i` (the Spec's named fallback for the start mechanism): not needed, since the
  scheduled task worked reliably and unelevated on the first attempt. Kept as the documented
  fallback only, per the Spec.
- Attempting SSH agent forwarding first and falling back to `git archive` only on failure:
  rejected for this ticket. The environment it was built in cannot exercise the forwarding
  path at all (no agent, rejected key), so a runtime fallback could never be verified working
  either; using the fallback directly is the honest choice, and it is recorded here so a later
  environment that *does* have working forwarding can revisit it.

**Consequences.** Each run's scheduled task and remote folder are named after its run id
(`clicktest-<run-id>`, `C:/clicktest/runs/<run-id>`), so two runs started at once do not
collide on names — but nothing yet stops two runs from racing for the one Desktop session's
focus and mouse at the same time; that is ticket #50's queue/lock, deliberately left out of
this ticket.

## Restore command (ticket #44): can the session be moved to the console over SSH?

**Context.** Ticket #26's decision (see above) left one open point only a build could
settle: "Whether `tscon` works when issued over SSH. If it does not, the restore command is
the reboot alone." `clicktest restore` (ticket #44, "Restore command, and leaving Remote
Desktop safely") needed to be built either way, so it is built to answer this question as
soon as it is run live, not to block on it.

**Decision.** `clicktest restore` first re-uses the Readiness check (`run_probe`, shared
with `clicktest check`) rather than acting blindly:

- **Already ready:** nothing is touched. No `tscon`, no reboot — just the one read-only
  probe call. This is the path that is safe to run against a healthy, already-active
  session with zero risk of reaching the reboot fallback.
- **Not ready:** the session is moved to the console with
  `tscon.exe <sessionId> /dest:console`, where `<sessionId>` is whichever session `quser`
  reports as `Active` (console or Remote Desktop — the Spec treats them the same; see
  `lib/clicktest/restore_judge.ps1`'s `Get-ActiveSessionId`, mirroring the
  `bootstrap.ps1` "disconnect to console" shortcut's own session-finding logic). The
  Readiness check is then re-run.
- **Still not ready after that:** the Target is rebooted
  (`shutdown.exe /r /t 0 /f`, `lib/clicktest/restore.sh`'s `reboot_target`), per ticket
  #26's decision and the Spec's fallback ("If it cannot [be moved to the console over
  SSH], the restore command is the reboot alone"). A reboot drops the SSH connection, so
  readiness cannot be confirmed synchronously; the command says to run `clicktest check`
  again once the Target is back.
- `--target local` and a malformed address are rejected (exit 5): a local session has no
  Remote Desktop session to restore.

**Measured so far.** `clicktest restore`'s decision logic (which branch runs when, and that
`move_session_to_console`/`reboot_target` are called exactly as many times as each branch
implies) is unit-tested with the Readiness probe and both Target-touching functions faked
out (`tests/clicktest/restore_test.sh`); `Get-ActiveSessionId`'s `quser`-text parsing is
unit-tested directly under `pwsh` (`tests/clicktest/restore_judge_test.ps1`). The
already-ready, nothing-touched path was confirmed live against the real Target
`vm-appqapoc-01` (its Desktop session was already active): `clicktest check` reported
`Target is ready.` immediately before the attempt.

**Live proof, 2026-12-03, run with a person following `infra/azure/HUMAN-CHECKLIST-44.md`.**

1. `clicktest check`: exit 0, `Target is ready.`
2. A person connected with Remote Desktop and closed the window without signing out.
   `quser` showed the session as `Disc`, and `clicktest check` exited 3 with
   "The Desktop session is disconnected (state: Disconnected)".
3. `clicktest restore`: the move to the console ran, the re-check still reported the
   session disconnected, so the command rebooted the Target and exited 3 with
   "Reboot issued".
4. The Target was back about 20 seconds later. Its boot time confirmed a real reboot,
   auto-logon gave an Active console session, and `clicktest check` exited 0.

| Open point | Answer |
|---|---|
| Does moving a genuinely disconnected session to the console over SSH work? | **No.** `tscon` issued over SSH did not reconnect the disconnected session; the session was still `Disc` when the command re-checked it. |

**So the restore command is, in practice, the reboot alone**, which is the Spec's named
fallback. No code change was needed: `cmd_restore` re-probes after the move and reboots when
the Readiness check still fails, and the reboot plus auto-logon did restore a ready
Target. A restore therefore costs a reboot and ends with exit 3 ("run `clicktest check`
again"), not exit 0. The "Disconnect to console" desktop shortcut from `bootstrap.ps1`,
used *before* closing Remote Desktop, remains the way to leave the Target without a reboot.

Two possible follow-ups, not done here:
- Run `tscon` from a scheduled task in the user's session instead of directly over SSH.
- Let `restore` wait for the Target and re-check after the reboot, so it can end with exit 0.

**Considered options**

- Always attempting `tscon` unconditionally, even on an already-ready session: rejected.
  The research (`docs/research/desktop-session-over-ssh.md`) documents `tscon`'s "you can't
  connect to the console session [as a source]" caveat but does not settle what happens when
  the *currently active* session's own id is handed to it as source while a live agent
  (ticket #45) may be mid-run on the same Target; gating the move behind a fresh not-ready
  result removes that risk entirely rather than relying on `tscon` being harmless in that
  case.
- Refusing to run while a lock is held: ticket #50's job (the queue/lock does not exist
  yet), deliberately left out of this ticket per its instructions.
