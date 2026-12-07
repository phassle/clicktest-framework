# Local mode from the Target's SSH shell (2026-12-07)

`./clicktest run --target local`, started from Git Bash in an SSH shell on the Target `vm-appqapoc-01`, in the agent's clone `C:\Source\phassle\clicktest-framework` at `develop` cf18f3c. It works as designed and needed no change. The decision it adds to is [ADR 0013](../docs/adr/0013-agent-on-the-target-over-ssh.md); the engine's routing is [ADR 0015](../docs/adr/0015-one-powershell-engine.md).

## What was shown

1. **`./clicktest check --target local`:** exit 0, `Resolution: 1280x1024`, `Target is ready.`
2. **`./clicktest run --target local`, clean tree:** exit 0 in 30 s. `Run 20261207T112235Z-cf18f3c-4h9u: target local, commit cf18f3c.`, `Evidence: evidence/20261207T112235Z-cf18f3c-4h9u`. TRX counters: total 12, executed 12, passed 12, failed 0. 24 screenshots: 12 at the top of the run folder and the same 12 again under vstest's own attachment folder (a known duplicate).
3. **An uncommitted change is tested.** One expected string in `tests/FrontDesk.ClickTests/FrontDeskClickTests.cs` was changed and left uncommitted. The run rebuilt it and exited 1: counters 12 executed, 11 passed, 1 failed (AS-5, "A search with no matches says so"), and `AS_5_A_search_with_no_matches_says_so.tree.txt` in the Evidence. After `git checkout -- <file>` the tree was clean, and the next run exited 0 with 12 of 12 passed.
4. **Afterwards:** no lock file and no run folder in `C:\clicktest`, no `clicktest-*` task, and `git status` clean. The Evidence folders sit under the clone's `evidence/`, which `.gitignore` covers.

## How the route was proven

- The SSH shell's PowerShell printed its own session id: 0.
- A second SSH connection polled the process table and the scheduled tasks during the run. It saw the engine (`Clicktest.ps1 run -SourceDir C:/Source/phassle/clicktest-framework`) and the build's runner in session 0, then the task `\clicktest-20261207T112235Z-cf18f3c-4h9u` running, its runner (`C:\clicktest\runs\<run-id>\desktop.ps1 -RunnerJob ...`), `testhost.exe` and each `FrontDesk.exe` in session 1, the Desktop session. The lock held `CALLER=agent@vm-appqapoc-01` while the test step ran.
- Paths: Git Bash hands the engine `/c/Source/...`; Git Bash's own argument conversion turns it into `C:/Source/...` before PowerShell sees it, so the engine needs no path handling of its own.

## What local mode gives, and what it does not

- **Gives:** a test of the working tree without a commit or a push, the same lock, Readiness check, build and Evidence as any other run.
- **Does not give:** a known commit. The run id and the `Run ...` line name `HEAD` (cf18f3c above) even when the tree is dirty, so the failed run's Evidence names a commit it does not belong to. `ssh://agent@localhost` refuses a dirty tree and an unpushed commit, so its Evidence always belongs to the commit it names. Keep it for the run before a pull request.

## Traps (do not repeat)

- **Sending a bash command through the SSH shell.** `& 'C:\Program Files\Git\bin\bash.exe' -lc '...'` from Windows PowerShell 5.1 loses double quotes inside the bash command, and then a pattern such as `'<Counters [^>]*>'` breaks bash's parsing. Keep the bash command free of quotes, and remember that unquoted braces brace-expand (`.{0,200}` became two file names). Simple commands with no quotes went through unchanged.
- **The CRLF warning on `git checkout -- <file>`** ("LF will be replaced by CRLF") is harmless: `git status` was clean afterwards.
