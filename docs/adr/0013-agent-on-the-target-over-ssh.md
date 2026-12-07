# The coding agent on the Target reaches its Desktop session over SSH to itself

> **2026-12-07:** [ADR 0015](0015-one-powershell-engine.md) makes every run take the lock, `local` too, so "takes no lock" in the first rejected option no longer holds. The decision stands.

> **2026-12-07, later:** `--target local` from the Target's own SSH shell (not a terminal in the Desktop session) is now shown: from Git Bash in session 0, the engine ran the test step through a scheduled task in the Desktop session, and 12 of 12 Click tests passed. What it gives the agent on the Target is a test of its working tree, uncommitted changes included, with no push. What `ssh://agent@localhost` still gives and it does not: the dirty-tree and pushed-commit checks, so the Evidence always belongs to a known commit. The decision stands: `ssh://agent@localhost` stays the agent's default, and `local` is for trying a change before it is committed. Details: `learnings/2026-12-07-local-mode-from-the-targets-ssh-shell.md`.

> **2026-12-07, later still:** two more paths are shown on the Target ([#93](https://github.com/phassle/clicktest-framework/issues/93)). From Git Bash in its Desktop session, `--target local` passed 12 of 12 with the engine running the test step itself. And with the Desktop session disconnected, `check` and `run` exited 3, and `clicktest restore` rebooted the Target and had it ready after 51 seconds. Details and what is still not shown: [known limitations](../known-limitations.md).

**Context.** Until now the Inner loop has needed two machines: the agent on a Mac or a PC, and the Target reached over SSH (ADR 0003). [Issue #67](https://github.com/phassle/clicktest-framework/issues/67) asks whether the agent (Claude Code) can run on the Target itself, writing and testing code on one machine, with the same flow. A shell reached over SSH is outside the Desktop session, so it cannot open the app's window. The agent therefore needs some way into that session.

**Decision.** The agent runs in an SSH session on the Target (a plain `ssh` or a Herdr pane), in a clone under `C:\Source\<owner>\<repo>`. It runs the Click tests with `CLICKTEST_TARGET=ssh://agent@localhost`, so `clicktest` takes its `ssh://` path to the same machine. `infra/azure/setup-agent.sh` sets this up, apart from the two logins (gh and Claude), which a person does.

**Why.** It is the only option where the flow is identical to every other caller's: the commit must be pushed and the tree clean, the queue/lock (ADR 0007) keeps several agents apart, `clicktest restore` is available, and the Evidence has the same shape. It needs no change to `clicktest`.

**Measured here (2026-12-06, `vm-appqapoc-01`, `develop` at 032ee76).** From Git Bash on the Target, `./clicktest check` reported ready (1024x768), and `./clicktest run` passed 12 of 12 Click tests. Then `claude -p` on the Target ran `./clicktest run` itself, with the same result: exit 0, 12 of 12 passed. `ssh`, `scp`, `tar` and the scheduled task into the Desktop session all ran unchanged under Git Bash on Windows. Git Bash's `ssh` must be the one used: Windows' own `ssh.exe` to `localhost` hung. Setup details and traps: `learnings/2026-12-06-agent-on-the-target.md`.

**What this changes in ADR 0003.** ADR 0003 kept the Target free of any credential. An agent working on the Target needs to clone, push and open pull requests, so the Target now holds a GitHub login, a Claude login, and a key for `agent@localhost`. This is fine for the POC. Before the machine works with no person at the keyboard ([issue #68](https://github.com/phassle/clicktest-framework/issues/68)), the GitHub login becomes a fine-grained token scoped to this repo.

**Considered options**

- **The agent in a terminal inside the Desktop session, with `CLICKTEST_TARGET=local`.** Rejected. `local` mode tests the working tree in place: it needs no push, takes no lock and has no `restore`, so the agent on the Target would follow a different flow from every other caller. It would also tie the agent to a Remote Desktop window, and closing that window breaks the session.
- **Making Windows OpenSSH (`ssh.exe`) work to `localhost`.** Not needed, because Git Bash's `ssh` works and is the one `clicktest` uses. Left uninvestigated.
