# The coding agent on the Target (2026-12-06)

Issue #67: Claude Code runs on the Target `vm-appqapoc-01` itself, writes the code there and runs the Click tests against the same machine through `CLICKTEST_TARGET=ssh://agent@localhost`. The flow is the same as from the Mac. The decision is [ADR 0013](../docs/adr/0013-agent-on-the-target-over-ssh.md).

**If the VM is deleted:** recreate it with `infra/azure/create-vm.sh`, then follow "Agent on the Target" in `infra/azure/README.md`. `infra/azure/setup-agent.sh` redoes every step below except the two logins. This file is the why behind each step.

## What it took

1. **Tools missing on a fresh Target.** `bootstrap.ps1` installs git and .NET only. Added with `winget --scope machine`: `GitHub.cli` (gh) and `OpenJS.NodeJS.LTS`. Claude Code comes from its native installer (`irm https://claude.ai/install.ps1 | iex`) into `C:\Users\agent\.local\bin`. Node is not needed by the native installer; it is there for skills and tools that use `npx`.
2. **Two PATH entries nobody adds.** git puts only `C:\Program Files\Git\cmd` on PATH, so `bash` was missing; add `C:\Program Files\Git\bin` to the machine PATH. The Claude installer only *prints* that `C:\Users\agent\.local\bin` is not on PATH; add it to the user PATH. Both show up in a new SSH session without restarting `sshd`.
3. **The repo is private, and the Target had no GitHub login.** That was by design until now (ADR 0003: the Mac sends the code with `git archive`, so the Target holds no credential). Working on the Target needs `gh auth login`, then `gh auth setup-git` and `gh repo clone`. A plain `git clone` over HTTPS fails silently here: it leaves nothing behind and prints nothing over SSH.
4. **SSH from the Target to itself.** `agent` needs its own key, and because `agent` is an administrator, `sshd_config` reads keys from `C:\ProgramData\ssh\administrators_authorized_keys`, not from `~/.ssh/authorized_keys`. Append the key there; `Add-Content` keeps the file's ACL (SYSTEM and Administrators only, which sshd requires).
5. **Logins are interactive, and both work over SSH.** `gh auth login` shows a one-time code for `github.com/login/device`; `claude` then `/login` shows a URL. Open both in the browser on the Mac. No Remote Desktop needed.
6. **`CLICKTEST_TARGET=ssh://agent@localhost`** in the user environment, so `./clicktest run` needs no flag, the same as on the Mac.
7. **Folder layout** for this and other POCs on the machine: `C:\Source\<owner>\<repo>`, the same as on the Mac.

Result: from Git Bash on the Target, `./clicktest check` reported ready (1024x768), and `./clicktest run` passed 12 of 12 Click tests. Then `claude -p` on the Target ran `./clicktest run` itself: exit 0, 12 of 12 passed. `clicktest` itself needed no change.

## Traps (do not repeat)

- **Green tests, useless screenshots.** On the recreated Target, all 24 screenshots of the first two green runs were byte-identical: Windows' "Choose privacy settings for your device" screen (`WWAHost.exe -ServerName:App.wwa`, the first-logon setup host) sat on top of the desktop. The Click tests still passed, because UI Automation reaches the app's window underneath; the screenshot is `Capture.Screen()`, so it shows whatever is on top. Only looking at a screenshot showed it. Fixed on the VM with the policy `HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE\DisablePrivacyExperience=1` and by stopping that `WWAHost.exe`; the third run's 12 screenshots all show the app. `bootstrap.ps1` now sets the policy, and issue #69 puts every screenshot in front of the reviewer on every pull request.

- **Sending a script to the Target over SSH.** The SSH shell is Windows PowerShell 5.1. Inline `-Command "..."` breaks on nested quotes, and `powershell -Command -` reading stdin runs the script line by line, so a multi-line `foreach { }` stops after its first line. Send it as `-EncodedCommand` (UTF-16LE, base64), as `setup-agent.sh` does. Without a console, PowerShell also writes progress as `#< CLIXML` lines on stderr; filter them out.
- **Native arguments from PowerShell 5.1.** It drops an empty argument (`ssh-keygen -N ''` prints its usage and creates no key) and strips inner double quotes (`bash -c '... -N "" ...'` gets a broken quote). Use `Start-Process -ArgumentList '<one string>'`.
- **Windows OpenSSH to localhost hangs.** `C:\Windows\System32\OpenSSH\ssh.exe agent@localhost` timed out even with `BatchMode` and `ConnectTimeout`, and left a hung `ssh.exe` behind. Git Bash's `ssh` works, and it is the one `clicktest` and Claude Code's Bash tool use. Not investigated further. Always give a test a timeout, for example by running it in `Start-Job` with `Wait-Job -Timeout`.
- **Post-quantum warning.** Git Bash's ssh prints a "not using a post-quantum key exchange" warning on stderr for every connection to the Target. Harmless; the run's result is unaffected.
- **"Logged in" is not proof.** The first Claude login did not complete, and `claude -p` answered `Not logged in · Please run /login`. Check with `claude -p 'Reply with exactly: ok'`. A completed login leaves `C:\Users\agent\.claude\.credentials.json`.

## Credentials now on the Target

This changes ADR 0003's "no credential of any kind is stored on the Target". Now on the VM: the owner's gh OAuth token (`repo`, `workflow` scopes) in `C:\Users\agent\AppData\Roaming\GitHub CLI\hosts.yml`, the Claude login, and a private key for `agent` that only opens `agent@localhost` (it sits in `administrators_authorized_keys`, so it also opens SSH from the VM to itself as an administrator). Before the machine works on its own (issue #68), replace the gh token with a fine-grained token scoped to this repo.
