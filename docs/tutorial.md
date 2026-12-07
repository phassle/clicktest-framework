# Tutorial: Click tests for a Windows desktop app, step by step

This tutorial sets up what this repo has proven: an agent (or a person) changes a Windows desktop app, runs **Click tests** that drive its real window, and gets back screenshots as **Evidence**. On every pull request, a reviewer sees each **Scenario** with its result and its screenshot.

It is written to be followed by an agent, step by step, and read by a person who wants to know why each step is there. Words in bold are defined in [GLOSSARY.md](../GLOSSARY.md). An agent can walk you through this: the [`setup-clicktest`](../.agents/skills/setup-clicktest/SKILL.md) skill. What you take and change to bring this to a team's own app, and what it costs to keep, is in the [adoption guide](adoption-guide.md).

## How it fits together

```mermaid
flowchart TD
    Spec["Spec<br/>a GitHub issue with Scenarios<br/>AS-1, AS-2 ... in Gherkin"] --> Code["Code + one Click test per Scenario<br/>method AS_1_..., category Spec-&lt;n&gt;"]
    Code --> Inner["Inner loop<br/>./clicktest run<br/>on a Windows desktop"]
    Inner -- "red: fix, run again" --> Code
    Inner -- "green" --> PR["Pull request"]
    PR --> Outer["Outer loop<br/>GitHub's Windows runner<br/>runs the same Click tests"]
    Outer --> Comment["Comment: Acceptance Scenarios (BDD)<br/>one row and one screenshot per Scenario"]
    Outer --> Page["evidence.html<br/>every Scenario beside its screenshot"]
```

The **Run command**, `./clicktest`, has one engine, written in PowerShell, that always runs on the Windows machine where the tests run. On your own Windows machine it runs right there. From a Mac, or to another Windows machine, `./clicktest` sends your pushed commit (the engine is part of it) over SSH, runs the engine there, and copies the Evidence back. The reasons are in [ADR 0015](adr/0015-one-powershell-engine.md); every option, exit code and the Evidence layout are in [docs/run-command.md](run-command.md).

A Click test needs a **Desktop session**: a logged-on Windows desktop where a window can open. Where that desktop is decides which way you set up:

```mermaid
flowchart TD
    Q{"Where do you work?"} -- "On a Windows PC" --> A["<b>Way A: your own Windows machine</b><br/>./clicktest run --target local<br/>Part 1"]
    Q -- "On a Mac, or the agent must not<br/>take over your desktop,<br/>or several agents at once" --> B["<b>Way B: a Target in Azure</b><br/>./clicktest run --target ssh://agent@vm<br/>Parts 3 to 5"]
    B --> C["<b>Way C (optional): the agent on the Target</b><br/>Part 6"]
    A --> O["The Outer loop on every pull request<br/>Part 2"]
    B --> O
```

| | Way A: your Windows machine | Way B: a Target in Azure |
|---|---|---|
| Where the Click tests run | your own desktop | a Windows VM's desktop, over SSH |
| What is tested | your working tree, uncommitted changes included | your pushed commit |
| Your mouse and keyboard while tests run | taken over: hands off | free |
| Several agents at once | they queue for your one desktop | they queue for the VM's desktop |
| Setup time | about 15 minutes | about an hour, plus an Azure subscription |

**Start with Way A** if you have a Windows machine. It is the shortest path, and it is the same command the Outer loop runs on GitHub.

Parts 1 to 6 use this repo's example app, the front desk app. To test your own app, do one of the ways first, then [Part 7](#part-7-your-own-app-in-your-own-repo). [Part 8](#part-8-someone-elses-app-built-on-the-target) is for an app whose repo you may only read.

Every step below has the same shape:

- **Who:** *person* (a browser login, a licence decision, a secret) or *agent* (can run it alone).
- **Why:** what breaks without it.
- **Do:** the exact commands.
- **Expect:** what success looks like. If you do not see it, check "If not" or [Part 9](#part-9-traps-already-found).

All shell commands are **bash**. On Windows that is **Git Bash** (it comes with Git for Windows); `clicktest` is a bash script that starts the PowerShell engine.

---

## Before you start: a machine with nothing on it

**Who:** person.
**Why:** an agent needs a clone of this repo to work in, and the setup doctor and the `setup-clicktest` skill live in it. This gets you to that point; from there an agent can take over.

**Do, on Windows (PowerShell; approve each install prompt):**

```powershell
winget install --id Git.Git --exact
winget install --id GitHub.cli --exact
```

Then open **Git Bash** from the Start menu. Use it for everything from here on.

**Do, on a Mac:** install Homebrew (the command is on [brew.sh](https://brew.sh)), then in Terminal:

```sh
brew install git gh
```

**Then, on both (Git Bash or Terminal):**

```sh
gh auth login                    # GitHub.com, HTTPS, log in with a web browser
mkdir -p ~/Source/phassle && cd ~/Source/phassle
gh repo clone phassle/App-QA-POC
cd App-QA-POC
git switch develop
bash .agents/skills/setup-clicktest/scripts/doctor.sh
```

**Expect:** the doctor prints one line per item (`OK`, `MISS`, `BAD` or `INFO`) and a `SUMMARY` line that says whether `local` and `ssh` are ready. It changes nothing.

From here, either start your coding agent in this folder and ask it to set up Click tests (it follows the `setup-clicktest` skill, which reads the doctor's report), or carry on yourself with Part 1 (Windows) or Part 3 (Mac).

---

## Part 1. Way A: your own Windows machine

### 1.1 Install the tools

**Who:** person (installs need admin rights).
**Why:** `clicktest` is bash and uses git; the app and the Click tests are .NET 8; `gh` talks to GitHub. The engine uses Windows PowerShell 5.1, which every Windows machine has.

**Do (PowerShell, as administrator):**

```powershell
winget install --id Git.Git --exact
winget install --id Microsoft.DotNet.SDK.8 --exact
winget install --id GitHub.cli --exact
```

Close and reopen the terminal, then open **Git Bash** (Start menu) for everything below.

**Expect (Git Bash):**

```sh
git --version
dotnet --list-sdks     # a line starting 8.0.
gh --version
```

### 1.2 The repo

**Who:** person (the GitHub login), then agent.

**Do:** if you have not cloned the repo yet, do the last block of [Before you start](#before-you-start-a-machine-with-nothing-on-it). Then, in the clone (Git Bash):

```sh
dotnet test tests/FrontDesk.Core.Tests/FrontDesk.Core.Tests.csproj
```

**Expect:** the unit tests pass.

### 1.3 Check that your desktop is ready

**Who:** agent.
**Why:** the **Readiness check** says, before anything is built, whether this machine can run Click tests: a Desktop session that is not locked, a screen of at least 1024x768, .NET and git. It is read-only.

**Do (Git Bash):**

```sh
./clicktest check --target local
```

**Expect:** `Resolution: <width>x<height>` and `Target is ready.`, exit code 0 (`echo $?`). If not, the output names each reason.

### 1.4 Run the Click tests on your own desktop

**Who:** agent, with a person's hands off the mouse and keyboard.
**Why:** this is the Inner loop at its shortest. `--target local` builds your checkout as it is and runs the Click tests in your own Desktop session: the app opens, gets clicked, and closes, 12 times.

```mermaid
sequenceDiagram
    participant You as Git Bash (your desktop)
    participant E as Engine (PowerShell)
    participant App as Front desk app
    You->>E: ./clicktest run --target local
    E->>E: build, take the lock, Readiness check
    loop each Click test
        E->>App: start it with a test database and a fixed date
        E->>App: click, type, read (UI Automation)
        E->>E: screenshot -> evidence/<run-id>/
        E->>App: close it
    end
    E->>E: release the lock
    E-->>You: exit code, then "Evidence: evidence/<run-id>"
```

**Do (Git Bash):**

```sh
./clicktest run --target local
```

Do not touch the mouse or keyboard until it finishes: the tests use them.

Every run takes the machine's lock, also here. A second run started on the same machine while one is testing, by another agent for example, waits for it and names the holder every 30 seconds; [docs/run-command.md](run-command.md) has the details.

**Expect:** the last line is `Evidence: evidence/<run-id>`, and exit code 0 (`echo $?`).

**If not:** the exit code says which kind of failure it is: a failed Click test (fix the code), a failed build, a machine that is not ready, a timeout, a wrong call, or a machine busy with another run. [docs/run-command.md](run-command.md) lists each code and where its Evidence is.

### 1.5 Look at the screenshots

**Who:** agent.
**Why:** a test can pass while the screen shows something else. It happened: twelve green tests whose screenshots all showed a Windows setup screen, because UI Automation reaches a window even when another one covers it.

**Do:** open at least one screenshot per run. It must show the app in the state its Scenario names. A screenshot can sit in a subfolder of the test framework's, so find them with:

```sh
find evidence/<run-id> -name '*.png'
```

### 1.6 The evidence page

**Who:** agent.
**Why:** one self-contained HTML page with every Scenario of the Spec, its Given/When/Then, its result and its screenshot: the same page the Outer loop puts in its artifact.

**Do (Git Bash):**

```sh
run=evidence/<run-id>
dotnet run --project src/PrComment/PrComment.csproj -- \
  --repo phassle/App-QA-POC --spec 40 \
  --click-tests-dir tests/FrontDesk.ClickTests \
  --trx "$run/test-results.trx" --evidence-dir "$run" --page-only
start "$run/evidence.html"
```

**Expect:** `Wrote the evidence page: evidence/<run-id>/evidence.html`, and a page that says "12 of 12 Scenarios passed".

That is Way A. Continue with Part 2 for pull requests.

---

## Part 2. The Outer loop: every pull request

**Who:** agent.
**Why:** a reviewer sees each Scenario's result and screenshot on the pull request, not only a green check.

Nothing to install: the workflow is in the repo (`.github/workflows/front-desk-click-test.yml`).

```mermaid
flowchart LR
    PR["Pull request"] --> T["click-test<br/>windows-2025 runner<br/>./clicktest run --target local<br/>writes evidence.html"]
    T --> A["Artifact<br/>click-test-evidence"]
    T --> B["evidence-branch<br/>screenshots force-pushed to<br/>evidence-pr-&lt;n&gt;"]
    B --> C["comment<br/>Acceptance Scenarios (BDD)<br/>for Spec #&lt;n&gt;"]
    Close["Pull request closed"] --> D["evidence-branch-cleanup<br/>deletes evidence-pr-&lt;n&gt;"]
```

- The job that runs the pull request's code gets no write permission. Only the job that copies PNG files out of the artifact may push, and it only pushes the screenshots ([ADR 0014](adr/0014-evidence-page-and-evidence-branch.md)).
- Each push replaces the previous screenshots, so nothing piles up.
- The workflow finds the Spec through the issues the pull request closes or mentions (`#<n>` in its title or body): a mentioned issue's parent, or the issue itself if it holds a fenced `gherkin` block.
- A pull request that mentions no Spec (docs, cleanup, infra) stays green. It gets no evidence page, and a plain comment: no Spec is linked, how to link one, and the Click test totals.

**Do:**

```sh
git switch -c ticket-<n>-<what>
git commit -am "..." && git push -u origin HEAD
gh pr create --base develop --title "..." --body "Closes #<ticket>"
gh pr checks <pr-number> --watch
```

**Expect:** the checks `checks`, `click-test`, `evidence-branch` and `comment` green, and the comment on the pull request.

**If not:** a pull request from a fork gets no comment (by design). In a new repo, Settings > Actions must allow workflows.

---

## Part 3. Way B: a Target in Azure

Use this when you work on a Mac, when the agent must not take over your own desktop, or when several agents test at once. The Target is a Windows VM that is always logged on; your machine reaches it over SSH through Tailscale.

```mermaid
flowchart LR
    subgraph Dev["Your machine: Mac or Windows (Git Bash)"]
        CT["./clicktest run"]
        EV["evidence/&lt;run-id&gt;/"]
    end
    subgraph Azure["Azure: vm-appqapoc-01 (Windows)"]
        SSH["OpenSSH<br/>shell: PowerShell 5.1"]
        Eng["C:\clicktest\runs\&lt;run-id&gt;<br/>the commit, with the engine in it<br/>build, lock, Readiness check"]
        Desk["Desktop session (user agent)<br/>auto-logon, no lock screen<br/>Click tests run here"]
    end
    CT -- "1 git archive of the commit" --> SSH
    SSH --> Eng
    Eng -- "2 scheduled task<br/>(an SSH shell has no screen)" --> Desk
    Desk -- "3 Evidence copied back" --> EV
```

### 3.1 Install the tools on your machine

**Who:** person.
**Why:** `create-vm.sh` uses the Azure CLI; `clicktest` uses `ssh`, `scp` and `git`; the Target is reached over Tailscale. .NET 8 on your machine is only for the unit tests and the evidence page; the Click tests are built on the Target.

**Do, on a Mac:**

```sh
brew install azure-cli gh git
brew install --cask dotnet-sdk@8 tailscale
```

`dotnet-sdk@8` is the .NET 8 SDK; Homebrew installs the newest SDK beside it. Homebrew marks that cask as deprecated, because .NET 8 is out of support, and plans to disable it in November 2027. If it is gone, install `dotnet-sdk` (the newest) and put `DOTNET_ROLL_FORWARD=Major` in front of `dotnet run` and `dotnet test`: that lets the .NET 8 tools run on the newer runtime.

**Do, on Windows (PowerShell as administrator), in addition to 1.1:**

```powershell
winget install --id Microsoft.AzureCLI --exact
winget install --id Tailscale.Tailscale --exact
```

Sign in to Tailscale once (its menu bar or tray icon). On Windows, run every command below in **Git Bash**, and use Git Bash's `ssh`: Windows' own `ssh.exe` has hung against this Target.

**Expect:** `az version` prints a JSON; `dotnet --list-sdks` has a line starting `8.0.`; the Tailscale icon shows Connected.

If you have not cloned the repo yet, do [Before you start](#before-you-start-a-machine-with-nothing-on-it).

### 3.2 An SSH key

**Who:** agent.
**Why:** the Target allows SSH by key only. `create-vm.sh` installs your public key on it. No key goes into the repo.

**Do:**

```sh
ls ~/.ssh/id_rsa.pub || ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""
```

Another key: set `SSH_PUBLIC_KEY_FILE=~/.ssh/id_ed25519.pub` when you run `create-vm.sh`.

### 3.3 Azure login and the Windows licence

**Who:** person.

**Do:**

```sh
az login
export SUBSCRIPTION="<name or id of your Azure subscription>"
az account show --subscription "$SUBSCRIPTION" --query name -o tsv
```

Then decide the Windows edition. Ask whoever runs your organization's Microsoft licensing: does it hold Microsoft 365 E3/E5, Windows Enterprise E3/E5 or Windows VDA E3/E5, assigned per user to someone accountable for this subscription? (Not a per-device licence. What qualifies, and why: `docs/research/windows-licence.md`.)

- **Yes:** Windows 11. Add `WINDOWS11_LICENSE_CONFIRMED=true` in 3.5. `vm-appqapoc-01` runs Windows 11.
- **No, or not sure:** the default, Windows Server 2022 with Desktop Experience. It needs no client licence, and UI Automation works the same.

Check that the image exists in your region (`swedencentral` unless you set `LOCATION`):

```sh
az vm image list-skus -l swedencentral -p MicrosoftWindowsDesktop -f windows-11 -o table      # Windows 11
az vm image list-skus -l swedencentral -p MicrosoftWindowsServer -f WindowsServer -o table    # the default
```

**Expect:** the subscription's name, a yes or no on the licence, and the SKU `create-vm.sh` uses in the table (`win11-24h2-ent`, or `2022-datacenter-azure-edition` for the default). If it is missing, pick another SKU from the table and set `IMAGE` to its full URN in 3.5. Keep the subscription id and the licence answer out of the repo and out of issues.

### 3.4 A Tailscale auth key

**Who:** person.
**Why:** the Target joins your Tailscale network, so no port is opened to the internet. Without Tailscale: `ACCESS=public-ip ALLOWED_SSH_SOURCE=<your IP>/32` (the script refuses `0.0.0.0/0`).

**Do:** Tailscale admin console > Settings > Keys > Generate auth key. Copy the `tskey-auth-...` value. Do not save it in the repo, and do not paste it into a chat with an agent.

### 3.5 Create the machine

**Who:** person, in their own terminal. The agent may write the command out, with a placeholder for the key, but does not run it: the key and the one-time admin password would end up in the agent's transcript.
**Why:** one script creates the resource group `rg-appqapoc` and the VM (`Standard_D4s_v5`, Trusted Launch, auto-shutdown at 18:00 UTC), then runs `infra/azure/bootstrap.ps1` on it. It costs money while the VM runs; a stopped VM costs only its disk.

```mermaid
flowchart LR
    S1["OpenSSH<br/>key only"] --> S2[".NET 8 SDK<br/>and git"] --> S3["Tailscale"] --> S4["Auto-logon<br/>for agent"] --> S5["No lock screen,<br/>no sleep,<br/>no privacy screen"] --> S6["'Disconnect to console'<br/>shortcut"] --> S7["Restart"]
```

**Do (person):**

```sh
TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
# with the licence confirmed in 3.3:
WINDOWS11_LICENSE_CONFIRMED=true TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
```

A second machine: add `VM_NUMBER=02`, and add a line for it to `infra/azure/servers.txt` (`vm-appqapoc-02  rg-appqapoc  agent`). Every variable is described at the top of `create-vm.sh`.

**Expect:** after several minutes, `exitCode` `0` in "Output from the installation", then `Done.`, the address `ssh://agent@vm-appqapoc-01`, and a password. **Save the password in a password manager: it is shown once.** You need it only for Remote Desktop. Then clear the terminal.

**Then (agent), to verify without seeing any secret:**

```sh
infra/azure/start-vm.sh --list                          # the new VM: VM running
ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new agent@vm-appqapoc-01 "exit 0" && echo reachable
```

The full Readiness check comes in 4.1.

### 3.6 Stop Tailscale from logging the Target out

**Who:** person.
**Why:** it happened: the VM was running, but unreachable, because Tailscale on it had logged out when its key expired.

**Do:** Tailscale admin console > Machines > `vm-appqapoc-01` > ... > **Disable key expiry**.

---

## Part 4. Way B, every day: start the Target

### 4.1 Start it and run the Readiness check

**Who:** agent.
**Why:** the VM deallocates every evening at 18:00 UTC to save money; a stopped VM only costs its disk.

**Do:**

```sh
infra/azure/start-vm.sh vm-appqapoc-01 --check
```

**Expect:**

```text
start-vm: vm-appqapoc-01 is: VM running
start-vm: ready: ssh://agent@vm-appqapoc-01
Resolution: 1280x1024
Target is ready.
```

**If not:**

- **"VM running", but SSH never answers:** Tailscale on the VM has probably logged out. Check it without the network:

  ```sh
  az vm run-command invoke -g rg-appqapoc -n vm-appqapoc-01 --command-id RunPowerShellScript \
    --scripts "& 'C:\Program Files\Tailscale\tailscale.exe' status"
  ```

  If it says "Logged out", run the same with `login --timeout=25s` instead of `status`, open the link it prints, approve the machine, then do 3.6.
- **Exit 3, about the Desktop session:** `./clicktest restore --target ssh://agent@vm-appqapoc-01` (see 4.4).

### 4.2 Set the screen size (once per VM)

**Who:** agent.
**Why:** the VM's desktop starts at 1024x768, the minimum the Readiness check accepts. Screenshots are easier to read at 1280x1024.

**Do:**

```sh
infra/azure/set-resolution.sh agent@vm-appqapoc-01            # 1280x1024; or give width and height
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expect:** `after=1280x1024 code=0`, then `Resolution: 1280x1024`. The size survives a reboot (measured). A Remote Desktop login may change it; if `Resolution:` changes, run the script again.

### 4.3 Name the Target once

**Who:** agent.

**Do:** add to `~/.zshrc` (Mac) or `~/.bashrc` (Git Bash):

```sh
export CLICKTEST_TARGET=ssh://agent@vm-appqapoc-01
```

Then `./clicktest check` and `./clicktest run` need no `--target`. `--target` still wins when both are set.

### 4.4 If you use Remote Desktop

**Who:** person.
**Why:** closing the Remote Desktop window leaves the Desktop session disconnected and locked, and Click tests then fail.

**Do:** before you close Remote Desktop, double-click **Disconnect to console** on the VM's desktop. That leaves the session on the console, unlocked, with no reboot.

If you forgot, the agent runs:

```sh
./clicktest restore --target ssh://agent@vm-appqapoc-01
```

It runs the Readiness check. A ready Target is left alone (exit 0). A Target that is not ready is rebooted, and `restore` waits until the Readiness check passes again: about a minute on `vm-appqapoc-01`. Auto-logon gives it a fresh Desktop session. It exits 0 when the Target is ready, and 3 if it is still not ready after `--wait` minutes (10 by default). While another run holds the Target's lock it refuses with exit 6 and names the holder; do not pass `--force` unless the person agrees that the other run may be cut off.

---

## Part 5. Way B: the Inner loop over SSH

**Who:** agent.
**Why:** the same Click tests as Way A, on the Target's desktop instead of yours. Your machine stays free, and several agents can share the Target: their runs queue for its one desktop.

**Do:** commit and push first. `clicktest run` refuses an unpushed commit or a dirty working tree (exit 5), so the Evidence always belongs to a known commit.

```sh
git status --short             # must be empty
git push
./clicktest run
```

**Expect:** `Evidence: evidence/<run-id>` and exit 0. Check the screenshots (1.5) and make the evidence page (1.6) the same way.

- **Exit 3:** the Target is not ready or not reachable: Part 4.
- **Exit 6:** another run held the Target for longer than `--wait` minutes. While it waits, a run names the holder every 30 seconds. Wait and run again, or give a longer `--wait`.
- **Ctrl-C** stops the run on the Target too, and releases its lock, so the next run does not wait for it.

The queue, the stale-lock takeover and every exit code: [docs/run-command.md](run-command.md).

---

## Part 6 (optional). Way C: the agent on the Target

Claude Code can run on the Target itself, over SSH. The Target then names itself as `ssh://agent@localhost`, so the flow is identical to Way B: pushed commit, queue, `restore`. Decision and reasons: [ADR 0013](adr/0013-agent-on-the-target-over-ssh.md). Both setups side by side: `docs/agent-setup.html`.

```mermaid
flowchart LR
    You["You: ssh agent@vm-appqapoc-01"] --> CC["Claude Code<br/>in the SSH session"]
    CC -- "./clicktest run<br/>CLICKTEST_TARGET=ssh://agent@localhost" --> Desk["The same VM's<br/>Desktop session"]
```

### 6.1 Install the tools

**Who:** agent.

```sh
infra/azure/setup-agent.sh agent@vm-appqapoc-01
```

It installs gh, Node.js and Claude Code, puts Git Bash and Claude Code on PATH, creates an SSH key for `agent@localhost`, and sets `CLICKTEST_TARGET=ssh://agent@localhost`. It is idempotent.

### 6.2 Log in

**Who:** person. Each login shows a link; open it in your own browser.

```sh
ssh agent@vm-appqapoc-01
gh auth login          # GitHub.com, HTTPS, log in with a web browser
claude                 # /login, wait for "Login successful", then /exit
exit
```

### 6.3 Clone and check

**Who:** agent.

```sh
infra/azure/setup-agent.sh agent@vm-appqapoc-01
```

**Expect:** the repos under `C:\Source\<owner>\<repo>` and the last line `Ready.`

### 6.4 Work there

```sh
ssh agent@vm-appqapoc-01            # lands in PowerShell
bash                                # Git Bash, which clicktest needs
cd /c/Source/phassle/App-QA-POC
./clicktest run
```

`./clicktest run --target local` from this same shell tests the working tree as it is, uncommitted changes included, with no push; the engine reaches the Desktop session through a scheduled task from here. Use it to try a change before you commit it. Use the default, `ssh://agent@localhost`, for the run whose Evidence must belong to a pushed commit, such as the one before a pull request.

**Note:** the Target now holds a GitHub login and a Claude login. Treat it as a machine with your credentials on it.

---

## Part 7. Your own app, in your own repo

This part brings Click tests to a Windows desktop app in a repo you own, built by `clicktest` like the example app. You copy the Run command and a few files from this repo, describe your app in `clicktest.config`, write a Click test project, and add the Outer loop workflow.

**This route has not been followed end to end yet.** Each step is what this repo does for the example app; Part 7 as a whole, in another repo, has not been run.

```mermaid
flowchart TD
    subgraph This["This repo (copy from it)"]
        RC["clicktest, lib/clicktest/<br/>clicktest.config"]
        Sh["tests/FrontDesk.ClickTests/Shared/"]
        Sk[".agents/skills/click-test/"]
        WF[".github/workflows/<br/>src/PrComment*"]
    end
    subgraph Yours["Your repo"]
        App["src/MyApp/<br/>your app"]
        Cfg["clicktest.config<br/>names your app"]
        CT["tests/MyApp.ClickTests/<br/>one Click test per Scenario"]
        Flow[".github/workflows/click-test.yml"]
    end
    RC --> Cfg
    Sh --> CT
    Sk --> CT
    WF --> Flow
    CT -- "ProjectReference:<br/>the .exe next to the tests" --> App
    Cfg -- "./clicktest run" --> T["A Target from Way A, B or C"]
```

`MyApp` stands for your app's name throughout.

**The person decides first:**

- which solution builds the app, and the name and place of the Click test project;
- the app's start state for a test: the data it opens, any fixed date, a clean settings folder;
- the first Scenario;
- whether a pull request gets only the Evidence artifact, or also the evidence page and the per-Scenario comment (that brings `src/PrComment*`);
- a test account, if the app sits behind a sign-in.

### 7.1 Copy the Run command and the skills

**Who:** agent, in a branch of the person's repo.
**Why:** nothing in `lib/clicktest/` names the example app; `clicktest.config` does.

**Do:** from this repo into the root of yours:

| Copy | What it is |
|---|---|
| `clicktest`, all of `lib/clicktest/` | the Run command and its engine, unchanged |
| `clicktest.config` | what is built and tested; you change it in 7.2 |
| the `evidence/` and `.clicktest-explore/` lines of `.gitignore` | Evidence and explore state stay out of git |
| `.agents/skills/click-test/` (and `.claude/skills/click-test`, a link to it, for Claude Code) | how an agent explores the app and writes a Click test |
| the first paragraph of `AGENTS.md` | the standing rule: unit tests first, then one Click test per Scenario |
| `infra/azure/`, only for Way B | the scripts that make a Target in Azure |

**Expect:** `bash <this repo>/.agents/skills/setup-clicktest/scripts/doctor.sh --root <your repo>` reports `OK run-command`.

### 7.2 Describe your app in clicktest.config

**Who:** agent.
**Why:** the build step restores and builds `CLICKTEST_SOLUTION` in Release. The test step runs `CLICKTEST_PROJECT` with `CLICKTEST_FILTER` and does not build, so `CLICKTEST_SOLUTION` must build the Click test project too. The simplest choice is the Click test project itself: its project reference builds the app.

**Do:** change the four lines:

```sh
CLICKTEST_SOLUTION=tests/MyApp.ClickTests/MyApp.ClickTests.csproj
CLICKTEST_PROJECT=tests/MyApp.ClickTests/MyApp.ClickTests.csproj
CLICKTEST_FILTER=FullyQualifiedName~MyApp.ClickTests
CLICKTEST_APP_EXE=src/MyApp/bin/Release/net8.0-windows/MyApp.exe
CLICKTEST_APP_ARGS=--data copy:fixtures/myapp.db
```

`CLICKTEST_APP_EXE` is the Release build of the app, for `clicktest explore`. `CLICKTEST_APP_ARGS` is what `clicktest explore start` starts it with; leave the line out if your app takes no arguments. An environment variable of the same name wins over the file for one run. What each line means: [docs/run-command.md](run-command.md).

### 7.3 The Click test project, from nothing

**Who:** agent.
**Why:** the shared files give every Click test the same start, the same waits and the same Evidence, so the test bodies stay short and read like their Scenarios.

**Do:** make `tests/MyApp.ClickTests/` with these files:

| File | Where it comes from | What it must do |
|---|---|---|
| `MyApp.ClickTests.csproj` | the block below | build the tests, and put the app's `.exe` next to them |
| `Shared/`: `ClickTestBase.cs`, `ClickTestEvidence.cs`, `ClickTestWait.cs` | copy the folder from `tests/FrontDesk.ClickTests/Shared/` unchanged | start the app before each test; after it, take the screenshot, dump the UI tree on failure, close the app; every wait, with named limits; the Evidence folder from `CLICKTEST_EVIDENCE_DIR` |
| `MyAppClickTestBase.cs` | write it, like `FrontDeskClickTestBase.cs` | your app's parts: where the `.exe` is, its start state and arguments, its page object |
| `MainWindowPage.cs` | like `FrontDeskWindow.cs` | the page object: the only place that knows the window's `AutomationId`s and calls FlaUI |
| `MyAppClickTests.cs` | like `FrontDeskClickTests.cs` | one test per Scenario |

The files in `Shared/` name no app; their namespace is `ClickTests.Shared`. Nothing inside them is changed.

**The project file:**

```xml
<Project Sdk="Microsoft.NET.Sdk">

  <PropertyGroup>
    <TargetFramework>net8.0-windows</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <!-- Restores and builds on a Mac too, for the unit test runs there. -->
    <EnableWindowsTargeting>true</EnableWindowsTargeting>
    <IsPackable>false</IsPackable>
  </PropertyGroup>

  <ItemGroup>
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="18.12.0" />
    <PackageReference Include="NUnit" Version="4.6.1" />
    <PackageReference Include="NUnit3TestAdapter" Version="6.4.0" />
    <PackageReference Include="FlaUI.Core" Version="5.0.0" />
    <PackageReference Include="FlaUI.UIA3" Version="5.0.0" />
  </ItemGroup>

  <ItemGroup>
    <!-- CHANGE: your app's project. Referenced so its .exe is copied next to
         the test binaries, not for its types: a Click test checks the text a
         user sees. -->
    <ProjectReference Include="..\..\src\MyApp\MyApp.csproj" />
  </ItemGroup>

  <ItemGroup>
    <!-- CHANGE or remove: the data each test starts from. -->
    <None Include="..\..\fixtures\my-app\start.db">
      <CopyToOutputDirectory>PreserveNewest</CopyToOutputDirectory>
      <Link>fixtures\my-app\start.db</Link>
    </None>
  </ItemGroup>

</Project>
```

These are the versions the example app's Click tests use. If the app cannot be a project reference (for example a .NET Framework app built some other way), leave the reference out and have `ResolveExePath` read the path from an environment variable.

**The one subclass.** `ClickTestBase<TPage>` takes your page object's type and asks for your app's parts:

| Member | Must you write it? | What it does |
|---|---|---|
| `ResolveExePath()` | yes | the full path of the built `.exe` |
| `CreatePage(Window window)` | yes | your page object for the main window; the tests reach it as `MainWindow` |
| `CreateStartState()` | no | before each test, put what the app reads (a database file, a settings folder) in a known state, such as a fresh temporary copy, so no test sees another's changes |
| `LaunchArguments()` | no, `""` by default | the app's start arguments; called after `CreateStartState()`, so it can name the copy |
| `RemoveStartState()` | no | after each test, once the app has closed, delete what `CreateStartState()` made |

For an imaginary app that opens a data file given as `--data <path>`:

```csharp
using ClickTests.Shared;
using FlaUI.Core.AutomationElements;

namespace MyApp.ClickTests;

public abstract class MyAppClickTestBase : ClickTestBase<MainWindowPage>
{
    private string? _dataCopy;

    // The project reference puts MyApp.exe next to the test binaries.
    protected override string ResolveExePath() =>
        Environment.GetEnvironmentVariable("MYAPP_EXE")
        ?? Path.Combine(AppContext.BaseDirectory, "MyApp.exe");

    protected override void CreateStartState()
    {
        _dataCopy = Path.Combine(Path.GetTempPath(), $"my-app-{Guid.NewGuid():N}.db");
        File.Copy(Path.Combine(AppContext.BaseDirectory, "fixtures", "my-app", "start.db"), _dataCopy);
    }

    protected override string LaunchArguments() => $"--data \"{_dataCopy}\"";

    protected override void RemoveStartState()
    {
        if (_dataCopy is not null)
        {
            File.Delete(_dataCopy);
        }
    }

    protected override MainWindowPage CreatePage(Window window) => new(window);
}
```

An app with no state of its own needs only the two required members. The example app's subclass, `tests/FrontDesk.ClickTests/FrontDeskClickTestBase.cs`, also passes a fixed date. What the base class does with them is the same for every app: the 30-second wait for the main window, the screenshot `<test name>.png` after every test, the UI tree dump `<test name>.tree.txt` after a failed one, and closing the app (killed if it has not closed after 5 seconds).

**The test class.** The pull request comment and the evidence page match a test to a Scenario by name: the class has the category `Spec-<n>`, where `<n>` is the Spec's issue number, and the method name starts with the Scenario id, `AS-1` written as `AS_1_`. The comment reads this from the source file line by line, so keep this shape:

```csharp
using NUnit.Framework;

namespace MyApp.ClickTests;

[TestFixture]
[Category("Spec-12")]
public class MyAppClickTests : MyAppClickTestBase
{
    [Test]
    [CancelAfter(120_000)] // One Click test, start to finish: 2 minutes.
    public void AS_1_Open_a_saved_order()
    {
        // Given the app is open with the start data (MyAppClickTestBase)

        // When
        MainWindow.OpenOrder("1001");

        // Then
        MainWindow.WaitForOrderTitle("Order 1001");
    }
}
```

- `[Category("Spec-<n>")]` on its own line, before the class. Not `[TestFixture, Category(...)]` on one line.
- `[Test]` on its own line, before each method; each test is `public void`.
- One test per Scenario. Two tests that claim the same Scenario fail the comment's check.
- The body holds no `AutomationId`, no FlaUI call and no wait: those live in the page object. How a test waits, and why a failed one is never retried: [docs/flaky-click-test-policy.md](flaky-click-test-policy.md).

**Expect:** `dotnet build tests/MyApp.ClickTests/MyApp.ClickTests.csproj` succeeds, on Windows or on a Mac.

### 7.4 The first Spec and Scenario

**Who:** agent drafts, person agrees.
**Why:** every Click test checks one Scenario, and the pull request comment reads the Scenarios from the Spec.

**Do:** open an issue in your repo with the Scenarios in one fenced `gherkin` block. Each Scenario line is `Scenario: AS-<n> <name>`, followed by its Given, When and Then:

````markdown
## Scenarios

```gherkin
Feature: Orders

  @Spec-12
  Scenario: AS-1 Open a saved order
    Given the app is open with the start data
    When the user opens order 1001
    Then the window shows "Order 1001"
```
````

A Scenario names what a user sees in the window, never a database row. The `spec-to-scenarios` skill can draft them from a Spec's acceptance criteria, if you have it; for a desktop app, put the Readiness check and the app's start arguments in place of its Playwright wording by hand ([known limitations](known-limitations.md#the-two-loops)).

**Expect:** the person approves the Scenario. Tickets for the Spec are its sub-issues, each with a `Covers:` line naming its Scenarios.

### 7.5 The first Click test

**Who:** agent, following the [`click-test`](../.agents/skills/click-test/SKILL.md) skill; a Target from Way A, B or C.
**Why:** a Click test is written against the running app, not from its source: explore it first, then find or add each `AutomationId`, then write the page object and the test.

**Do:** follow the skill. It explores the app with `./clicktest explore` (start, screenshot, tree, act, stop), then runs `./clicktest run`.

`clicktest explore start` starts the app with `CLICKTEST_APP_ARGS` from `clicktest.config`, or with the arguments after `--`: `./clicktest explore start -- <your app's arguments>`. An argument `copy:<path>` gives the app its own copy of a file it writes to, for that session. See [the Run command](run-command.md).

**Expect:** `./clicktest run` exits 0, and the screenshot shows the app in the state the Scenario names (1.5).

### 7.6 The Outer loop workflow

**Who:** agent writes it; the person opens or approves the pull request.
**Why:** the same Click tests on every pull request, on GitHub's Windows runner, with the Evidence uploaded.

**Do:** if you chose the comment and the evidence page, also copy `src/PrComment/`, `src/PrComment.Core/` and `.github/workflows/evidence-branch-cleanup.yml` unchanged. Then add `.github/workflows/click-test.yml`. It is cut down from this repo's `.github/workflows/front-desk-click-test.yml`, and is a starting point that has not itself been run. The places to change are marked `CHANGE`:

```yaml
name: Click tests

on:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  click-test:
    runs-on: windows-2025            # CHANGE 1: a named image, never windows-latest
    timeout-minutes: 15              # CHANGE 1: build plus Click tests, with room
    permissions:
      contents: read
      issues: read
      pull-requests: read
    outputs:
      artifact-url: ${{ steps.upload-evidence.outputs.artifact-url }}
    steps:
      - uses: actions/checkout@v4

      - uses: actions/setup-dotnet@v4
        with:
          dotnet-version: '8.0.x'    # CHANGE 2: your app's SDK; PrComment needs 8.0.x as well

      - name: Run the Click tests
        shell: bash
        run: bash ./clicktest run --target local

      # From here: only with src/PrComment* copied.
      - name: Write the evidence page
        if: always() && github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository
        shell: bash
        env:
          GH_TOKEN: ${{ github.token }}
          REPO: ${{ github.repository }}
          PR: ${{ github.event.pull_request.number }}
        run: |
          trx="$(find evidence -maxdepth 2 -name 'test-results.trx' 2>/dev/null | head -n1 || true)"
          [[ -n "$trx" ]] || { echo "No test report, so no evidence page."; exit 0; }
          dotnet run --project src/PrComment/PrComment.csproj --configuration Release -- \
            --repo "$REPO" --pr "$PR" \
            --click-tests-dir tests/MyApp.ClickTests \
            --trx "$trx" --evidence-dir "$(dirname "$trx")" --page-only
          # CHANGE 3 above: --click-tests-dir

      - name: Upload the Evidence
        id: upload-evidence
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: click-test-evidence
          path: evidence
          if-no-files-found: warn

  # The screenshots on a branch of their own, for the comment to show. The
  # only job that may write never runs the pull request's code.
  evidence-branch:
    needs: click-test
    if: always() && needs.click-test.result != 'skipped' && github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository
    runs-on: ubuntu-24.04
    timeout-minutes: 5
    permissions:
      contents: write
    outputs:
      sha: ${{ steps.push.outputs.sha }}
    steps:
      - uses: actions/download-artifact@v4
        continue-on-error: true
        with:
          name: click-test-evidence
          path: evidence
      - name: Push the screenshots to evidence-pr-${{ github.event.pull_request.number }}
        id: push
        shell: bash
        env:
          GH_TOKEN: ${{ github.token }}
          BRANCH: evidence-pr-${{ github.event.pull_request.number }}
          REPO: ${{ github.repository }}
          PR: ${{ github.event.pull_request.number }}
        run: |
          mkdir shots
          find evidence -name '*.png' -exec cp {} shots/ \; 2>/dev/null || true
          [[ -n "$(ls -A shots)" ]] || { echo "No screenshots; nothing to push."; exit 0; }
          cd shots
          git init -q -b "$BRANCH"
          git config user.name 'github-actions[bot]'
          git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
          git add -A
          git commit -q -m "Click test screenshots for #$PR, run $GITHUB_RUN_ID"
          git push -q --force "https://x-access-token:${GH_TOKEN}@github.com/${REPO}.git" "HEAD:refs/heads/$BRANCH"
          echo "sha=$(git rev-parse HEAD)" >> "$GITHUB_OUTPUT"

  comment:
    needs: [click-test, evidence-branch]
    if: always() && needs.click-test.result != 'skipped' && github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository
    runs-on: ubuntu-24.04
    timeout-minutes: 10
    permissions:
      contents: read
      issues: read
      pull-requests: write
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-dotnet@v4
        with:
          dotnet-version: '8.0.x'
      - uses: actions/download-artifact@v4
        continue-on-error: true
        with:
          name: click-test-evidence
          path: evidence
      - name: Comment the Scenario results on the pull request
        shell: bash
        env:
          GH_TOKEN: ${{ github.token }}
          EVIDENCE_ARTIFACT_URL: ${{ needs.click-test.outputs.artifact-url }}
          SHOTS_SHA: ${{ needs.evidence-branch.outputs.sha }}
          REPO: ${{ github.repository }}
          PR: ${{ github.event.pull_request.number }}
        run: |
          trx="$(find evidence -maxdepth 2 -name 'test-results.trx' 2>/dev/null | head -n1 || true)"
          shots=()
          [[ -z "${SHOTS_SHA:-}" ]] || shots=(--screenshot-base-url "https://github.com/${REPO}/blob/${SHOTS_SHA}")
          dotnet run --project src/PrComment/PrComment.csproj --configuration Release -- \
            --repo "$REPO" --pr "$PR" \
            --click-tests-dir tests/MyApp.ClickTests \
            --trx "${trx:-}" --evidence-url "${EVIDENCE_ARTIFACT_URL:-}" \
            "${shots[@]}"
          # CHANGE 3 above: --click-tests-dir
```

| Mark | What to change |
|---|---|
| CHANGE 1 | the runner image and the time limit, if your app needs another image or takes longer to build |
| CHANGE 2 | the .NET SDK your app needs. Keep `8.0.x` too while `PrComment` targets .NET 8: `dotnet-version` takes several lines |
| CHANGE 3 | `--click-tests-dir`: your Click test project's folder, in both places |
| no comment wanted | keep only `checkout`, `setup-dotnet`, `Run the Click tests` and `Upload the Evidence`; drop the other two jobs and `evidence-branch-cleanup.yml` |

The hosted runner's desktop is 1024x768; your app's window must fit it.

**Expect:** on the first pull request that mentions the Spec, the checks `click-test`, `evidence-branch` and `comment` are green, and the comment shows `AS-1` with its screenshot. A pull request that mentions no Spec gets the plain "no Spec" comment and stays green.

---

## Part 8. Someone else's app, built on the Target

Use this for an app in a repo you may only read: it is cloned and built by hand on the Target, and `clicktest` builds and runs only the Click tests, kept in a repo of your own. It was tried on a large WinForms app (.NET Framework 4.8, about 70 projects): built on the Target, its sign-in dialog tested with four green Click tests, and its evidence page made. **That app's code, Click tests and notes are kept outside this repo.**

```mermaid
flowchart TD
    subgraph Theirs["Their repo (read-only)"]
        AppCode["The app's code"]
    end
    subgraph Yours["A repo you may push to<br/>(the app's own repo, or a private one of yours)"]
        Tools["clicktest + lib/clicktest/<br/>copied from this repo"]
        Tests["tests/Other.ClickTests/<br/>one Click test per Scenario"]
    end
    subgraph Target["The Target"]
        Clone["C:\Source\&lt;owner&gt;\&lt;app&gt;<br/>cloned, push blocked, built by hand"]
        Exe["the app's .exe"]
    end
    AppCode -- "clone" --> Clone --> Exe
    Tools -- "./clicktest run with<br/>CLICKTEST_SOLUTION/PROJECT/FILTER" --> Target
    Tests -- "start the .exe" --> Exe
```

**Rules for someone else's app:**

- Never push to their repo. Make pushing impossible in the clone, not just avoided.
- Never copy their code, their names or notes about them into a repo they do not own. Keep the Click tests in the app's own repo or in a private repo of your own.
- Tokens and passwords are typed by the person who owns them, never passed through the agent.

### 8.1 Get the app onto the Target

**Who:** person (access), then agent.

1. **An account with read access** to their repo. Log it in on the Target (`gh auth login`), then make your own account active again (`gh auth switch -u <you>`), because the active account is also used for your other work there.
2. **Clone it read-only.** Run this with `infra/azure/run-on-target.sh agent@vm-appqapoc-01 clone.ps1` (it sends a PowerShell file over SSH so its quotes survive):

   ```powershell
   $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
   New-Item -ItemType Directory -Force -Path C:\Source\<owner> | Out-Null
   Set-Location C:\Source\<owner>
   gh auth switch -u <account-with-access>
   gh repo clone <owner>/<app>
   Set-Location <app>
   git remote set-url --push origin NO-PUSH-read-only-clone
   git remote -v
   gh auth switch -u <you>
   ```

   **Expect:** `origin NO-PUSH-read-only-clone (push)`.
3. **Private packages** (if it restores from a private NuGet feed): the person creates a token with only `read:packages`, and adds the feed in their own SSH session on the Target, from the home folder: `dotnet nuget add source <feed-url> -n <name> -u <account> -p <token>`. On Windows the password is stored encrypted.

### 8.2 Build it

**Who:** agent.
**Why:** an older WinForms solution often does not build with `dotnet build` alone. Each error hid the next one:

```mermaid
flowchart LR
    E1["MSB3644<br/>reference assemblies<br/>for v4.8 not found"] -- "Developer Pack,<br/>exactly 4.8" --> E2["MSB3822 / MSB3823<br/>.resx with images"]
    E2 -- "Visual Studio<br/>Build Tools" --> E3["MSB3325<br/>password-protected<br/>strong-name key"]
    E3 -- "/p:SignAssembly=false" --> OK["The app builds"]
```

**Do:** run with `infra/azure/run-on-target.sh` (about 15 minutes and 10 GB for the installs):

```powershell
winget install --id Microsoft.DotNet.Framework.DeveloperPack_4 --version 4.8 --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity --override "--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Workload.ManagedDesktopBuildTools --add Microsoft.Net.Component.4.8.TargetingPack --includeRecommended"
Set-Location C:\Source\<owner>\<app>
& 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe' <App>.sln /restore /p:Configuration=Debug /p:SignAssembly=false /m /v:m /nologo /clp:ErrorsOnly
```

- **Exactly 4.8:** winget's default is 4.8.1, and `net48` projects still fail with it.
- **Signing off** changes nothing in their repo; a local test build does not need their key. A test project that reaches the app's internals through a signed `InternalsVisibleTo` will not compile then; the app itself does.

**Expect:** the app's `.exe` under its `bin` folder.

### 8.3 Look at the app before writing a Scenario

**Who:** agent.
**Why:** a Scenario must describe what the app really does, and a Click test needs a way to find each element.

**Do:** start the app in the Desktop session (through a scheduled task, as `lib/clicktest/win/Desktop.ps1` does from an SSH shell), take a screenshot, and dump its UI Automation tree: control type, name, `AutomationId`, class, enabled. Try each interaction by hand and check what changed.

**What a real app may show:**

| Found | What it means for the Click tests |
|---|---|
| It starts behind a sign-in that opens a browser | without a test account, only the sign-in dialog is testable |
| Every `AutomationId` is a number, new on every start (a window handle) | find elements by visible text (`Name`) and by position (the box after its label); fragile, so the first thing to bring to their code is a `Name` on every control |
| Buttons and text boxes show up as `Pane` | tell them apart by class name (`WindowsForms10.BUTTON...`, `WindowsForms10.EDIT...`) |
| A text box has no `ValuePattern` | type with a real click and keys |
| `SetFocus` left the keyboard in another window, and the keys went there | bring the window to the front, click the field, and check the focused element before typing |

### 8.4 Write the Spec and the Click tests

**Who:** agent, with the person agreeing on the Scenarios.

1. **The Spec:** as in [7.4](#74-the-first-spec-and-scenario), in the repo that holds the Click tests, each Scenario checked by hand in 8.3. Write down what has to wait (for example a test account) under its own heading.
2. **The Click tests:** a project as in [7.3](#73-the-click-test-project-from-nothing), with two differences: no project reference to the app (its code is not in your repo), and `ResolveExePath()` in your subclass returns where the `.exe` is on the Target, from an environment variable.

### 8.5 Run them

**Who:** agent.
**Why:** the app itself is not built by `clicktest`: it is already on the Target from 8.2. So `CLICKTEST_SOLUTION` names only the Click test project. Set the lines in `clicktest.config`, or for one run as below.

**Do:** commit and push the test repo, then:

```sh
CLICKTEST_SOLUTION=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_PROJECT=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_FILTER='FullyQualifiedName~Other.ClickTests' \
./clicktest run --target ssh://agent@vm-appqapoc-01
```

**Expect:** exit 0, and one screenshot per test showing the app in the state its Scenario names.

### 8.6 When GitHub's runner cannot build the app

**Who:** agent.
**Why:** the hosted runner has no access to their repo or their packages, and no Build Tools. Do the Outer loop's steps from your machine instead, with the same tool, from the Inner loop run:

1. The evidence page, as in 1.6, with `--spec <n>` and `--click-tests-dir tests/Other.ClickTests`.
2. Optionally, the pull request comment: push the screenshots to a parentless branch of their own, then run `PrComment` without `--page-only`, with `--pr <n>` and `--screenshot-base-url https://github.com/<owner>/<repo>/blob/<commit>`. Delete that branch by hand when the pull request closes.

---

## Part 9. Traps already found

| Symptom | Cause | Fix |
|---|---|---|
| VM "running", SSH does not answer | Tailscale on the VM logged out (key expired) | 4.1 "If not", then 3.6 |
| Green tests, every screenshot shows a Windows setup screen | the first-logon privacy screen covers the app | `bootstrap.ps1` sets `DisablePrivacyExperience=1`; on an older VM set `HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE\DisablePrivacyExperience=1` and stop `WWAHost.exe` |
| A script over SSH stops after its first line, or its quotes break | the Target's SSH shell is Windows PowerShell 5.1 | `infra/azure/run-on-target.sh` (sends it as `-EncodedCommand`) |
| `ssh-keygen -N ''` on the Target prints its usage | PowerShell 5.1 drops empty arguments | `Start-Process -ArgumentList '<one string>'` |
| `ssh` hangs, on Windows | Windows' own `ssh.exe` | Git Bash's `ssh` |
| `git clone` of a private repo does nothing on the Target | no Git credentials there | `gh auth login`, then `gh repo clone` |
| Keys typed into the wrong window | `SetFocus` did not move the keyboard focus | 8.3 |
| `MSB3644` for v4.8 after installing the Developer Pack | winget installed 4.8.1 | `--version 4.8` (8.2) |
| `MSB3822` / `MSB3823` | `dotnet build` and `.resx` files with images | Visual Studio Build Tools (8.2) |
| `MSB3325` | password-protected strong-name key | `/p:SignAssembly=false` (8.2) |
| Small, hard-to-read screenshots | the VM's 1024x768 desktop | `infra/azure/set-resolution.sh` (4.2) |
| The comment says "No Spec is linked to this pull request" | none of the issues the pull request closes or mentions is a Spec or one of its tickets | mention the Spec or one of its tickets as `#<n>` in the pull request's title or body, then push again |
| `dotnet run` fails on a Mac with only a newer .NET | the tools target .NET 8 | install `dotnet-sdk@8` (3.1), or put `DOTNET_ROLL_FORWARD=Major` in front |
| A Click test is missing from the comment ("no test") | the category or method name does not have the shape the comment reads | 7.3, "The test class" |

More, with the reasons: `learnings/2026-12-06-agent-on-the-target.md`, [docs/known-limitations.md](known-limitations.md), and the ADRs in `docs/adr/`.
