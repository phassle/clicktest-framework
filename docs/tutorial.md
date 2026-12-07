# Tutorial: Click tests for a Windows desktop app, step by step

This tutorial sets up what this repo has proven: an agent (or a person) changes a Windows desktop app, runs **Click tests** that drive its real window, and gets back screenshots as **Evidence**. On every pull request, a reviewer sees each **Scenario** with its result and its screenshot.

It is written to be followed by an agent, step by step, and read by a person who wants to know why each step is there. Words in bold are defined in [GLOSSARY.md](../GLOSSARY.md). An agent can walk you through this: the [`setup-clicktest`](../.agents/skills/setup-clicktest/SKILL.md) skill.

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
| Several agents at once | no | yes, they queue |
| Setup time | about 15 minutes | about an hour, plus an Azure subscription |

**Start with Way A** if you have a Windows machine. It is the shortest path, and it is the same command the Outer loop runs on GitHub.

Every step below has the same shape:

- **Who:** *person* (a browser login, a licence decision, a secret) or *agent* (can run it alone).
- **Why:** what breaks without it.
- **Do:** the exact commands.
- **Expect:** what success looks like. If you do not see it, check "If not" or [Part 8](#part-8-traps-already-found).

All shell commands are **bash**. On Windows that is **Git Bash** (it comes with Git for Windows); `clicktest` is a bash script.

---

## Part 1. Way A: your own Windows machine

### 1.1 Install the tools

**Who:** person (installs need admin rights).
**Why:** `clicktest` is bash and uses git; the app and the Click tests are .NET 8; `gh` talks to GitHub.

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
dotnet --list-sdks     # 8.0.x
gh --version
```

### 1.2 The repo

**Who:** person (the GitHub login), then agent.

**Do (Git Bash):**

```sh
gh auth login                           # GitHub.com, HTTPS, log in with a web browser
mkdir -p /c/Source/phassle && cd /c/Source/phassle
gh repo clone phassle/App-QA-POC
cd App-QA-POC
git switch develop
dotnet test tests/FrontDesk.Core.Tests/FrontDesk.Core.Tests.csproj
```

**Expect:** the unit tests pass.

### 1.3 Run the Click tests on your own desktop

**Who:** agent, with a person's hands off the mouse and keyboard.
**Why:** this is the Inner loop at its shortest. `--target local` builds your checkout as it is and runs the Click tests in your own Desktop session: the app opens, gets clicked, and closes, 12 times.

```mermaid
sequenceDiagram
    participant You as Git Bash (your desktop)
    participant App as Front desk app
    You->>You: dotnet build FrontDesk.sln
    loop each Click test
        You->>App: start it with a test database and a fixed date
        You->>App: click, type, read (UI Automation)
        You->>You: screenshot -> evidence/<run-id>/
        You->>App: close it
    end
    You->>You: Evidence: evidence/<run-id>
```

**Do (Git Bash):**

```sh
./clicktest run --target local
```

Do not touch the mouse or keyboard until it finishes: the tests use them.

**Expect:** the last line is `Evidence: evidence/<run-id>`, and exit code 0 (`echo $?`).

| Exit | Meaning | What to do |
|---|---|---|
| 0 | every Click test passed | done |
| 1 | a Click test failed | the screenshot and `*.tree.txt` in the Evidence folder show why |
| 2 | the build failed | `build-output.log` in the Evidence folder |
| 4 | timeout | the screenshot shows what was on screen |
| 5 | a wrong call | read the message |

**Note:** in `local` mode the screenshots sit in the test framework's own subfolders under `evidence/<run-id>/`. Find them with `find evidence/<run-id> -name '*.png'`.

### 1.4 Look at the screenshots

**Who:** agent.
**Why:** a test can pass while the screen shows something else. It happened: twelve green tests whose screenshots all showed a Windows setup screen, because UI Automation reaches a window even when another one covers it.

**Do:** open at least one screenshot per run. It must show the app in the state its Scenario names.

### 1.5 The evidence page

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

Nothing to install: the workflow is in the repo.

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
- A pull request linked to no Spec (docs, cleanup, infra) stays green: it gets no evidence page, and its comment says no Spec is linked, how to link one, and the Click test totals.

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
        Build["C:\clicktest\runs\&lt;run-id&gt;<br/>build"]
        Desk["Desktop session (user agent)<br/>auto-logon, no lock screen<br/>Click tests run here"]
    end
    CT -- "1 git archive of the commit" --> SSH
    SSH --> Build
    Build -- "2 scheduled task /it<br/>(an SSH session has no screen)" --> Desk
    Desk -- "3 Evidence copied back" --> EV
```

### 3.1 Install the tools on your machine

**Who:** person.
**Why:** `create-vm.sh` uses the Azure CLI; `clicktest` uses `ssh`, `scp` and `git`; the Target is reached over Tailscale.

**Do, on a Mac:**

```sh
brew install azure-cli gh git
brew install --cask dotnet-sdk tailscale
```

**Do, on Windows (PowerShell as administrator), in addition to 1.1:**

```powershell
winget install --id Microsoft.AzureCLI --exact
winget install --id Tailscale.Tailscale --exact
```

Sign in to Tailscale once (its menu bar or tray icon). On Windows, run every command below in **Git Bash**, and use Git Bash's `ssh`: Windows' own `ssh.exe` has hung against this Target.

**Expect:** `az version` prints a JSON; the Tailscale icon shows Connected.

If you have not cloned the repo yet, do 1.2 (on a Mac: `~/Source/phassle` instead of `/c/Source/phassle`). If the Mac has only .NET 10 and no .NET 8, put `DOTNET_ROLL_FORWARD=Major` in front of `dotnet run` and `dotnet test`.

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

Then decide the Windows edition:

- **A per-user licence is confirmed** (Microsoft 365 E3/E5, Windows Enterprise E3/E5 or Windows VDA E3/E5): Windows 11. Add `WINDOWS11_LICENSE_CONFIRMED=true` in 3.5. `vm-appqapoc-01` runs Windows 11.
- **Not sure:** the default, Windows Server 2022 with Desktop Experience. It needs no client licence, and UI Automation works the same.

Details: `infra/azure/HUMAN-CHECKLIST.md`, steps 1 and 2. Keep the subscription id out of the repo and out of issues.

### 3.4 A Tailscale auth key

**Who:** person.
**Why:** the Target joins your Tailscale network, so no port is opened to the internet. Without Tailscale: `ACCESS=public-ip ALLOWED_SSH_SOURCE=<your IP>/32` (the script refuses `0.0.0.0/0`).

**Do:** Tailscale admin console > Settings > Keys > Generate auth key. Copy the `tskey-auth-...` value. Do not save it in the repo.

### 3.5 Create the machine

**Who:** agent, with the key from 3.4.
**Why:** one script creates the resource group `rg-appqapoc` and the VM (`Standard_D4s_v5`, Trusted Launch, auto-shutdown at 18:00 UTC), then runs `infra/azure/bootstrap.ps1` on it:

```mermaid
flowchart LR
    S1["OpenSSH<br/>key only"] --> S2[".NET 8 SDK<br/>and git"] --> S3["Tailscale"] --> S4["Auto-logon<br/>for agent"] --> S5["No lock screen,<br/>no sleep,<br/>no privacy screen"] --> S6["'Disconnect to console'<br/>shortcut"] --> S7["Restart"]
```

**Do:**

```sh
TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
# with the licence confirmed in 3.3:
WINDOWS11_LICENSE_CONFIRMED=true TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
```

A second machine: add `VM_NUMBER=02`, and add a line for it to `infra/azure/servers.txt` (`vm-appqapoc-02  rg-appqapoc  agent`). Every variable is described at the top of `create-vm.sh`.

**Expect:** after several minutes, `exitCode` `0` in "Output from the installation", then `Done.`, the address `ssh://agent@vm-appqapoc-01`, and a password. **Save the password in a password manager: it is shown once.** You need it only for Remote Desktop.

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
infra/azure/set-resolution.sh agent@vm-appqapoc-01            # 1280x1024
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expect:** `after=1280x1024 code=0`, then `Resolution: 1280x1024`. Whether it survives a restart is not yet checked: look at `Resolution:` after one. A Remote Desktop login can change it; run the script again after one.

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

**Do:** before you close Remote Desktop, double-click **Disconnect to console** on the VM's desktop. If you forgot: `./clicktest restore --target ssh://agent@vm-appqapoc-01`. It moves the session back, and reboots only if that is not enough.

---

## Part 5. Way B: the Inner loop over SSH

**Who:** agent.
**Why:** the same Click tests as Way A, on the Target's desktop instead of yours. Your machine stays free, and several agents can share the Target: their test steps queue.

**Do:** commit and push first. `clicktest run` refuses an unpushed commit or a dirty working tree (exit 5), so the Evidence always belongs to a known commit.

```sh
git status --short             # must be empty
git push
./clicktest run
```

**Expect:** `Evidence: evidence/<run-id>` and exit 0. The exit codes are those in 1.3, plus:

| Exit | Meaning | What to do |
|---|---|---|
| 3 | the Target is not ready or not reachable | Part 4 |
| 6 | another run holds the Target | wait, or `--wait <minutes>` |

Here the screenshots are at the top of `evidence/<run-id>/`. Check them (1.4) and make the evidence page (1.5) the same way.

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

**Note:** the Target now holds a GitHub login and a Claude login. Treat it as a machine with your credentials on it.

---

## Part 7. Another app

The tooling is not tied to the demo app. This part points it at another app, built from its own repo. It was tried on a large, real WinForms app (.NET Framework 4.8, about 70 projects): built on the Target, its sign-in dialog tested with four green Click tests, and its evidence page made. **That app's code, Click tests and notes are kept outside this repo.**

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

### 7.1 Get the app onto the Target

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

### 7.2 Build it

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

### 7.3 Look at the app before writing a Scenario

**Who:** agent.
**Why:** a Scenario must describe what the app really does, and a Click test needs a way to find each element.

**Do:** start the app in the Desktop session (through a scheduled task with `/it`, as `infra/azure/set-resolution.ps1` does), take a screenshot, and dump its UI Automation tree: control type, name, `AutomationId`, class, enabled. Try each interaction by hand and check what changed.

**What a real app may show:**

| Found | What it means for the Click tests |
|---|---|
| It starts behind a sign-in that opens a browser | without a test account, only the sign-in dialog is testable |
| Every `AutomationId` is a number, new on every start (a window handle) | find elements by visible text (`Name`) and by position (the box after its label); fragile, so the first thing to bring to their code is a `Name` on every control |
| Buttons and text boxes show up as `Pane` | tell them apart by class name (`WindowsForms10.BUTTON...`, `WindowsForms10.EDIT...`) |
| A text box has no `ValuePattern` | type with a real click and keys |
| `SetFocus` left the keyboard in another window, and the keys went there | bring the window to the front, click the field, and check the focused element before typing |

### 7.4 Write the Spec and the Click tests

**Who:** agent, with the person agreeing on the Scenarios.

1. **The Spec:** an issue, in the repo that holds the Click tests, with the Scenarios in one fenced `gherkin` block, ids `AS-1`, `AS-2`, ..., each checked by hand in 7.3. Write down what has to wait (for example a test account) under its own heading.
2. **The Click tests:** a test project beside a copy of `clicktest` and `lib/clicktest/`:

   | File | What it does |
   |---|---|
   | `Other.ClickTests.csproj` | `net8.0-windows`, NUnit, FlaUI; no reference to the app's code; `ClickTestEvidence.cs` and `ClickTestWait.cs` copied from `tests/FrontDesk.ClickTests/Shared/` |
   | `AppLocator.cs` | where the `.exe` is on the Target, overridable by an environment variable |
   | `ClickTestBase.cs` | stops a leftover instance, starts the app, waits for its first window; after each test takes the screenshot `<method name>.png`, dumps the UI tree on failure, closes the app |
   | `<Window>Page.cs` | one page object per window: the only place that knows how to find its elements |
   | `<Feature>ClickTests.cs` | `[Category("Spec-<n>")]`, one test per Scenario: `AS_1_...`, `AS_2_...` |

### 7.5 Run them

**Who:** agent.
**Why:** `clicktest.config` names what `clicktest run` builds and tests: the front desk app in this repo. Change its lines, or set the same variables for one run as below ([docs/run-command.md](run-command.md)). The app itself is not built by `clicktest`: it is already on the Target from 7.2.

**Do:** commit and push the test repo, then:

```sh
CLICKTEST_SOLUTION=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_PROJECT=tests/Other.ClickTests/Other.ClickTests.csproj \
CLICKTEST_FILTER='FullyQualifiedName~Other.ClickTests' \
./clicktest run --target ssh://agent@vm-appqapoc-01
```

**Expect:** exit 0, and one screenshot per test showing the app in the state its Scenario names.

### 7.6 When GitHub's runner cannot build the app

**Who:** agent.
**Why:** the hosted runner has no access to their repo or their packages, and no Build Tools. Do the Outer loop's steps from your machine instead, with the same tool, from the Inner loop run:

1. The evidence page, as in 1.5, with `--spec <n>` and `--click-tests-dir tests/Other.ClickTests`.
2. Optionally, the pull request comment: push the screenshots to a parentless branch of their own, then run `PrComment` without `--page-only`, with `--pr <n>` and `--screenshot-base-url https://github.com/<owner>/<repo>/blob/<commit>`. Delete that branch by hand when the pull request closes.

---

## Part 8. Traps already found

| Symptom | Cause | Fix |
|---|---|---|
| VM "running", SSH does not answer | Tailscale on the VM logged out (key expired) | 4.1 "If not", then 3.6 |
| Green tests, every screenshot shows a Windows setup screen | the first-logon privacy screen covers the app | `bootstrap.ps1` sets `DisablePrivacyExperience=1`; on an older VM set `HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE\DisablePrivacyExperience=1` and stop `WWAHost.exe` |
| A script over SSH stops after its first line, or its quotes break | the Target's SSH shell is Windows PowerShell 5.1 | `infra/azure/run-on-target.sh` (sends it as `-EncodedCommand`) |
| `ssh-keygen -N ''` on the Target prints its usage | PowerShell 5.1 drops empty arguments | `Start-Process -ArgumentList '<one string>'` |
| `ssh` hangs, on Windows | Windows' own `ssh.exe` | Git Bash's `ssh` |
| `git clone` of a private repo does nothing on the Target | no Git credentials there | `gh auth login`, then `gh repo clone` |
| Keys typed into the wrong window | `SetFocus` did not move the keyboard focus | 7.3 |
| `MSB3644` for v4.8 after installing the Developer Pack | winget installed 4.8.1 | `--version 4.8` (7.2) |
| `MSB3822` / `MSB3823` | `dotnet build` and `.resx` files with images | Visual Studio Build Tools (7.2) |
| `MSB3325` | password-protected strong-name key | `/p:SignAssembly=false` (7.2) |
| Small, hard-to-read screenshots | the VM's 1024x768 desktop | `infra/azure/set-resolution.sh` (4.2) |
| The comment says "No Spec is linked to this pull request" | none of the issues the pull request closes or mentions is a Spec or one of its tickets (before 2026-12-07 this failed both jobs with "Could not find a Spec") | mention the Spec or one of its tickets as `#<n>` in the pull request's title or body, then push again |
| `dotnet run` fails on a Mac with only .NET 10 | the tools target .NET 8 | `DOTNET_ROLL_FORWARD=Major` in front |

More, with the reasons: `learnings/2026-12-06-agent-on-the-target.md`, `docs/known-limitations.md`, and the ADRs in `docs/adr/`.
