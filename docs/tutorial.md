# Tutorial: set up Click tests for a Windows desktop app, from nothing to evidence on a pull request

This tutorial sets up everything this repo has proven: a Windows machine in Azure (the **Target**) where a coding agent can build a desktop app, drive its real UI with **Click tests**, and bring back screenshots as **Evidence**. A pull request then shows every **Scenario** with its result and its screenshot.

It is written to be followed by an agent, step by step, and read by a person who wants to know why each step is there. Words in bold are defined in `GLOSSARY.md`.

- **Parts 1 to 5** set up the Target and run the Click tests for this repo's own demo app (the front desk app, Spec #40).
- **Part 6** (optional) runs the coding agent on the Target itself.
- **Part 7** points the same flow at another app, using TimeXtender Data Integration (TDI) as the worked example.
- **Part 8** lists the traps already found, with their fixes.

Every step has the same shape:

- **Who:** *person* (needs a browser login, a licence decision or a secret) or *agent* (can run it alone).
- **Why:** what breaks without it.
- **Do:** the exact commands.
- **Expect:** what success looks like. If you do not see it, stop and check "If not" or Part 8.

Commands marked **Mac** run in a terminal on the Mac, in the repo's root folder. Commands marked **Target** run on the Windows machine.

## How it works, in one picture

```text
 Mac (the developer and the coding agent)             Azure: the Target (Windows, vm-appqapoc-01)
 ┌──────────────────────────────────┐   Tailscale   ┌───────────────────────────────────────────┐
 │ repo: App-QA-POC                 │ ── SSH ─────> │ OpenSSH server (shell: PowerShell 5.1)    │
 │ ./clicktest run                  │               │ C:\clicktest\runs\<run-id>\  build + test │
 │   1 git archive of the commit ───┼──────────────>│ Desktop session: user agent, auto-logon,  │
 │   2 build over SSH               │               │   no lock screen; tests run here through  │
 │   3 test through a scheduled task│               │   a scheduled task (/it), because an SSH  │
 │   4 copy the Evidence back  <────┼───────────────│   session has no screen                   │
 │ evidence/<run-id>/  *.png, .trx  │               └───────────────────────────────────────────┘
 └──────────────────────────────────┘
          │ git push, pull request
          v
 GitHub: the Outer loop (.github/workflows/front-desk-click-test.yml)
   hosted windows-2025 runner: ./clicktest run --target local
   -> evidence.html in the artifact, screenshots on branch evidence-pr-<n>,
      one comment per pull request: "Acceptance Scenarios (BDD) for Spec #<n>"
```

- The **Inner loop** is the left side: a developer or agent runs `./clicktest run` against the Target and gets the result in about a minute.
- The **Outer loop** is the bottom: the same Click tests on every pull request, on GitHub's own Windows machine.
- A **Spec** is a GitHub issue whose Scenarios are written in Gherkin, each with an id (`AS-1`, `AS-2`, ...). Each Scenario has exactly one Click test; its method name starts with the id (`AS_1_...`) and its class carries `[Category("Spec-<n>")]`. That is how the pull request comment and the evidence page match results to Scenarios.

---

## Part 1. The Mac

### 1.1 Install the tools

**Who:** person (or an agent with admin rights on the Mac).
**Why:** `create-vm.sh` uses the Azure CLI, `clicktest` uses `ssh`, `scp` and `git`, the evidence page is built with .NET, and the Target is reached over Tailscale.

**Do (Mac):**

```sh
brew install azure-cli gh git
brew install --cask dotnet-sdk tailscale
```

Open the Tailscale app once and sign in to your Tailscale network.

**Expect:**

```sh
az version            # prints a JSON with "azure-cli"
gh --version
dotnet --list-sdks    # at least one SDK, 8.0 or newer
# and the Tailscale menu bar icon shows Connected
```

If the Mac has only a newer .NET (10) and no .NET 8 runtime, run the repo's .NET tools with `DOTNET_ROLL_FORWARD=Major` in front, as the commands in Part 5 do.

### 1.2 An SSH key

**Who:** agent.
**Why:** the Target allows SSH by key only, no password. `create-vm.sh` installs the Mac's public key on the Target. No key ever goes into the repo.

**Do (Mac):** check for a key; create one only if none exists.

```sh
ls ~/.ssh/id_rsa.pub || ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""
```

To use another key (for example `~/.ssh/id_ed25519.pub`), set `SSH_PUBLIC_KEY_FILE=~/.ssh/id_ed25519.pub` when you run `create-vm.sh`.

### 1.3 The repo

**Who:** person (GitHub login), then agent.

**Do (Mac):**

```sh
gh auth login                          # GitHub.com, HTTPS, log in with a web browser
mkdir -p ~/Source/phassle && cd ~/Source/phassle
gh repo clone phassle/App-QA-POC
cd App-QA-POC
git switch develop
bash tests/run.sh                       # the bash and PowerShell unit tests
```

**Expect:** `All test files passed.`

---

## Part 2. Create the Target in Azure

### 2.1 Azure login and subscription

**Who:** person.

**Do (Mac):**

```sh
az login
export SUBSCRIPTION="<name or id of your Azure subscription>"
az account show --subscription "$SUBSCRIPTION" --query name -o tsv
```

**Expect:** the subscription's name. Keep the subscription id out of the repo and out of issues.

### 2.2 Decide Windows 11 or Windows Server

**Who:** person (a licence decision).
**Why:** Windows 11 in Azure needs a per-user licence (Microsoft 365 E3/E5, Windows Enterprise E3/E5 or Windows VDA E3/E5). Without one, use the default: Windows Server 2022 with Desktop Experience. It needs no client licence, and UI Automation works the same.

- Licence confirmed: add `WINDOWS11_LICENSE_CONFIRMED=true` in step 2.4. (`vm-appqapoc-01` runs Windows 11.)
- Not sure: leave it out.

Details: `infra/azure/HUMAN-CHECKLIST.md`, steps 1 and 2.

### 2.3 A Tailscale auth key

**Who:** person.
**Why:** the Target joins your Tailscale network, so no port is opened to the internet. Without Tailscale, use `ACCESS=public-ip ALLOWED_SSH_SOURCE=<your IP>/32` instead (the script refuses `0.0.0.0/0`).

**Do:** in the Tailscale admin console, Settings > Keys > Generate auth key (one-off is enough). Copy the `tskey-auth-...` value; do not save it in the repo.

### 2.4 Create the machine

**Who:** agent, with the key from 2.3 given by the person.
**Why:** one script creates the resource group `rg-appqapoc` and the machine (`Standard_D4s_v5`, Trusted Launch, auto-shutdown at 18:00 UTC), then runs `infra/azure/bootstrap.ps1` on it, which:

1. installs OpenSSH (key-only, keys in `C:\ProgramData\ssh\administrators_authorized_keys`, because `agent` is an administrator),
2. installs the .NET 8 SDK and git (Chocolatey),
3. joins Tailscale,
4. turns on auto-logon for `agent` (so there is always a **Desktop session**),
5. turns off the screen lock, screen saver and sleep, and the first-logon privacy screen,
6. puts a "Disconnect to console" shortcut on the desktop (for Remote Desktop users, see 3.4),

then restarts the machine so auto-logon takes effect.

**Do (Mac):**

```sh
TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
# with the licence confirmed in 2.2:
WINDOWS11_LICENSE_CONFIRMED=true TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
```

A second machine: add `VM_NUMBER=02`. Every variable is described at the top of `create-vm.sh`.

**Expect:** after several minutes, `exitCode` `0` in the "Output from the installation", then `Done.` and the address `ssh://agent@vm-appqapoc-01`, and a generated password. **Save the password in a password manager; it is shown once.** You need it only for Remote Desktop.

### 2.5 Stop Tailscale from logging the Target out

**Who:** person.
**Why:** found on 2026-12-06: the VM was running, sshd was running, but the Mac could not reach it, because Tailscale on the VM had logged out when its key expired.

**Do:** in the Tailscale admin console, Machines > `vm-appqapoc-01` > ... > **Disable key expiry**.

### 2.6 Add the machine to `servers.txt`

**Who:** agent. Only for a new machine name; `vm-appqapoc-01` is already listed.
**Why:** `infra/azure/start-vm.sh` and the `start-server` skill start a machine by name from this list.

**Do:** add one line to `infra/azure/servers.txt`: `<name> <resource-group> <ssh-user>`, for example `vm-appqapoc-02  rg-appqapoc  agent`.

---

## Part 3. Check the Target, every day

### 3.1 Start it and run the Readiness check

**Who:** agent.
**Why:** the machine deallocates every evening at 18:00 UTC to save money. A stopped machine only costs its disk.

**Do (Mac):**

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

- "VM running" but SSH never answers: Tailscale on the VM is probably logged out. Check with `az vm run-command invoke -g rg-appqapoc -n vm-appqapoc-01 --command-id RunPowerShellScript --scripts "& 'C:\Program Files\Tailscale\tailscale.exe' status"`. If it says "Logged out", get a login link with `--scripts "& 'C:\Program Files\Tailscale\tailscale.exe' login --timeout=25s"`, open the link and approve the machine, then do 2.5.
- Exit code 3 with a message about the Desktop session: run `./clicktest restore --target ssh://agent@vm-appqapoc-01` (see 3.4).

### 3.2 Set the screen size

**Who:** agent. Once per machine.
**Why:** the console session starts at 1024x768, the minimum the Readiness check accepts. Screenshots on the evidence page are easier to read at 1280x1024.

**Do (Mac):**

```sh
infra/azure/set-resolution.sh agent@vm-appqapoc-01            # 1280x1024
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expect:** `after=1280x1024 code=0`, then `Resolution: 1280x1024`. The size is saved for the console session (`CDS_UPDATEREGISTRY`); that it survives a restart is not yet checked, so look at `Resolution:` after one. A Remote Desktop login can change it; run the script again after one.

### 3.3 Name the Target once

**Who:** agent.

**Do (Mac):** add to `~/.zshrc`:

```sh
export CLICKTEST_TARGET=ssh://agent@vm-appqapoc-01
```

Then `./clicktest check` and `./clicktest run` need no `--target`. `--target` still wins when both are set.

### 3.4 If you use Remote Desktop

**Who:** person.
**Why:** closing the Remote Desktop window leaves the Desktop session disconnected and locked; Click tests then fail.

**Do:** before you close Remote Desktop, double-click **Disconnect to console** on the desktop. If you forgot: `./clicktest restore --target ssh://agent@vm-appqapoc-01` (it reboots only if moving the session back is not enough).

---

## Part 4. The Inner loop: run the Click tests

### 4.1 Run them

**Who:** agent.
**Why:** this is the loop a coding agent uses after every change: build the pushed commit on the Target, run every Click test in the Desktop session, get the result and the screenshots back.

**Do (Mac):** commit and push first; `clicktest run` refuses an unpushed commit or a dirty working tree (exit 5), so the Evidence always belongs to a known commit.

```sh
git status --short             # must be empty
git push
./clicktest run
```

**Expect:** the last line is `Evidence: evidence/<run-id>`, and the exit code says what happened:

| Exit | Meaning | What to do |
|---|---|---|
| 0 | every Click test passed | done |
| 1 | a Click test failed | open the screenshot and `*.tree.txt` in the Evidence folder |
| 2 | the build failed | `build-output.log` in the Evidence folder |
| 3 | the Target is not ready | Part 3 |
| 4 | timeout | the screenshot of the desktop shows why |
| 5 | wrong call: no Target, unpushed commit, dirty tree | fix the call |
| 6 | another run holds the Target | wait, or `--wait <minutes>` |

The Evidence folder holds one screenshot per test (`AS_1_Search_for_a_member.png`, ...), `test-results.trx` and the logs. `evidence/` is ignored by git.

### 4.2 Look at the screenshots, not only the exit code

**Who:** agent.
**Why:** found on 2026-12-06: twelve green tests whose screenshots all showed a Windows setup screen instead of the app. UI Automation reaches a window underneath another one, so a test can pass while the screen shows something else.

**Do:** open at least one screenshot per run (an agent can read a PNG). It must show the app in the state its Scenario names.

### 4.3 Make the evidence page locally

**Who:** agent.
**Why:** the same page the Outer loop puts in its artifact: every Scenario of the Spec, its Given/When/Then, its result and its screenshot, in one self-contained HTML file.

**Do (Mac):**

```sh
run=evidence/<run-id>
DOTNET_ROLL_FORWARD=Major dotnet run --project src/PrComment/PrComment.csproj -- \
  --repo phassle/App-QA-POC --spec 40 \
  --click-tests-dir tests/FrontDesk.ClickTests \
  --trx "$run/test-results.trx" --evidence-dir "$run" --page-only
open "$run/evidence.html"
```

**Expect:** `Wrote the evidence page: evidence/<run-id>/evidence.html`, and a page that says "12 of 12 Scenarios passed".

---

## Part 5. The Outer loop: a pull request

**Who:** agent.
**Why:** a reviewer sees each Scenario's result and screenshot on the pull request, not only a green check.

Nothing to install: the workflow is in the repo. On every pull request to this repo, `.github/workflows/front-desk-click-test.yml`:

1. runs the unit tests and `./clicktest run --target local` on a hosted `windows-2025` runner,
2. writes `evidence.html` and uploads the Evidence as the artifact `click-test-evidence`,
3. force-pushes the screenshots to the branch `evidence-pr-<n>` (one fresh commit each time, so old screenshots never pile up),
4. posts or updates one comment, **Acceptance Scenarios (BDD) for Spec #<n>**, with a row and a screenshot per Scenario.

`evidence-branch-cleanup.yml` deletes `evidence-pr-<n>` when the pull request closes.

**Do (Mac):**

```sh
gh pr create --base develop --title "..." --body "Closes #<ticket>"
gh pr checks <pr-number> --watch
```

The workflow finds the Spec through the issues the pull request closes or mentions (`#<n>` in its title or body): a mentioned issue's parent, or the issue itself if it holds a fenced `gherkin` block.

**Expect:** checks `checks` and `click-test` green, and the comment on the pull request.

**If not:** a fork's pull request gets no comment (by design). In a new repo, Settings > Actions must allow workflows; the jobs ask for their own permissions (`contents: write` only for the job that pushes screenshots).

---

## Part 6 (optional). The coding agent on the Target

Instead of the Mac, Claude Code can run on the Target itself, over SSH, with the identical flow: the Target names itself as `ssh://agent@localhost`. Decision and reasons: `docs/adr/0013-agent-on-the-target-over-ssh.md`. Both setups side by side: `docs/agent-setup.html`.

### 6.1 Install the tools

**Who:** agent.

**Do (Mac):**

```sh
infra/azure/setup-agent.sh agent@vm-appqapoc-01
```

It installs gh, Node.js and Claude Code, puts Git Bash and Claude Code on PATH, creates an SSH key for `agent@localhost`, and sets `CLICKTEST_TARGET=ssh://agent@localhost`. It is idempotent: run it again any time.

### 6.2 Log in

**Who:** person. Both logins show a link; open it in the Mac's browser.

**Do:**

```sh
ssh agent@vm-appqapoc-01
gh auth login          # GitHub.com, HTTPS, log in with a web browser
claude                 # /login, wait for "Login successful", then /exit
exit
```

### 6.3 Clone and check

**Who:** agent.

**Do (Mac):**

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

## Part 7. Point the flow at another app (worked example: TDI)

The Click test tooling is not tied to the demo app. This part repeats the flow for TimeXtender Data Integration (TDI), a large WinForms app (`DataManager.sln`, 71 projects, 70 of them .NET Framework 4.8), built from its own private repo. Result on 2026-12-06: built and started on the Target, 4 of 4 Click tests green for its Sign In dialog, evidence page and pull request comment made. Details and measurements: `learnings/2026-12-06-tdi-build-on-the-target.md`.

**Rule for someone else's app: never push to their repo, and never copy their code into ours.** Their code is cloned read-only on the Target and built there. Our repo holds only the Spec, the Click tests and the notes.

### 7.1 Access to their repo

**Who:** person.
**Why:** a private repo and private packages need an account with access.

**Do:** get a GitHub account with read access to the repo (for TDI: `per-hassle_tix` on `TxEngineering/timeXtender-saas-data-integration`). Log it in on the Target, then make your own account the active one again, because the active account is also the one this repo's work on the Target uses:

```sh
ssh agent@vm-appqapoc-01
gh auth login                       # log in as the account with access
gh auth switch -u phassle           # your own account active again
gh auth status                      # both accounts listed, phassle active
```

### 7.2 Clone it read-only

**Who:** agent.
**Why:** pushing must be impossible, not just avoided.

**Do (Mac):** write this to a file, for example `/tmp/clone.ps1`, and run it with `infra/azure/run-on-target.sh agent@vm-appqapoc-01 /tmp/clone.ps1`:

```powershell
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
New-Item -ItemType Directory -Force -Path C:\Source\timeXtender | Out-Null
Set-Location C:\Source\timeXtender
gh auth switch -u per-hassle_tix
gh repo clone TxEngineering/timeXtender-saas-data-integration
Set-Location timeXtender-saas-data-integration
git remote set-url --push origin NO-PUSH-read-only-clone
git remote -v
gh auth switch -u phassle
```

**Expect:** `origin ... (fetch)` with the GitHub URL, and `origin NO-PUSH-read-only-clone (push)`. To fetch later, switch to the account with access first.

### 7.3 Their private package feed

**Who:** person. The token must not pass through the agent.
**Why:** TDI restores packages from GitHub Packages.

**Do:**

1. As the account with access, create a classic personal access token at https://github.com/settings/tokens/new with **only** the `read:packages` scope.
2. In your own SSH session on the Target, from the home folder (not inside a repo):

   ```powershell
   dotnet nuget add source https://nuget.pkg.github.com/TxEngineering/index.json -n TxEngineering -u per-hassle_tix -p <token>
   ```

   On Windows the password is stored encrypted; `--store-password-in-clear-text` is for macOS and Linux only.

**Expect:** `Package source with Name: TxEngineering added successfully.`

### 7.4 The build tools

**Who:** agent. About 15 minutes; needs about 10 GB of disk (check with `Get-PSDrive C`).
**Why:** a .NET Framework 4.8 WinForms solution does not build with `dotnet build` alone:

- `MSB3644`: the 4.8 reference assemblies are missing: install the 4.8 Developer Pack. **Exactly 4.8:** winget's default is 4.8.1, and `net48` projects still fail with it.
- `MSB3822`/`MSB3823`: `.resx` files with images need the full MSBuild from Visual Studio Build Tools.

**Do (Mac):** run this file with `infra/azure/run-on-target.sh`:

```powershell
winget install --id Microsoft.DotNet.Framework.DeveloperPack_4 --version 4.8 --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity --override "--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Workload.ManagedDesktopBuildTools --add Microsoft.Net.Component.4.8.TargetingPack --includeRecommended"
Get-ChildItem 'C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework' -Name
& "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -products * -requires Microsoft.Component.MSBuild -find MSBuild\**\Bin\MSBuild.exe
```

**Expect:** `v4.8` in the list, and the path `C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe`.

### 7.5 Build it

**Who:** agent. About 7 minutes on `Standard_D4s_v5`.
**Why:** `/p:SignAssembly=false` because their strong-name key (`TimeXtenderStrongName.pfx`) is password-protected (`MSB3325`). A local test build does not need it, and the switch changes nothing in their repo.

**Do (Mac):** run this file with `infra/azure/run-on-target.sh`:

```powershell
Set-Location C:\Source\timeXtender\timeXtender-saas-data-integration
$msbuild = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe'
& $msbuild DataManager.sln /restore /p:Configuration=Debug /p:SignAssembly=false /m /v:m /nologo /clp:ErrorsOnly
Test-Path DataManager\bin\x64\Debug\timeXtender.exe
```

**Expect:** `True` at the end. The build reports errors in `OEM.Tests` only (it uses OEM's internals through a signed `InternalsVisibleTo`); the app itself builds.

### 7.6 Look at the app before writing a Scenario

**Who:** agent.
**Why:** a Scenario must describe what the app really does, and a Click test needs a way to find each element. The demo app sets an `AutomationId` on every control; a real app may not.

**Do:** start the app in the Desktop session (through a scheduled task with `/it`, as `set-resolution.ps1` does), take a screenshot, and dump its UI Automation tree: control type, name, `AutomationId`, class, enabled. Try each interaction by hand before you write it down: type, click, and check what changed.

**What TDI showed:**

- It starts with a **Get Started / Sign In** dialog over a disabled main window. Signing in opens a browser to an identity provider, which a Click test cannot finish without a test account. Only the dialog is testable without one.
- **No usable `AutomationId`s:** every id is a window handle, new on each start. Elements are found by visible text (`Name`), and the email box as the element after the "Email:" label.
- Buttons and the text box show up as `Pane`, and the text box has no `ValuePattern`: typing means a real click and keys.
- **Focus trap:** UI Automation's `SetFocus` left the keyboard in another window (Windows Terminal) and the keys went there. Bring the dialog to the front, click the field, and check the focused element before typing.

### 7.7 Write the Spec

**Who:** agent, with the person agreeing on the Scenarios.

**Do:** create an issue in this repo with the Scenarios in one fenced `gherkin` block, ids `AS-1`, `AS-2`, ..., each checked by hand in 7.6. TDI's is Spec #77 (four Scenarios: the app asks to sign in; Sign in waits for an email; typing an email enables it; clearing it disables it again). Write down what waits for a test account under its own heading.

### 7.8 Write the Click tests

**Who:** agent.

**Do:** one test project per app, next to the demo app's: `tests/Tdi.ClickTests/`.

| File | What it does |
|---|---|
| `Tdi.ClickTests.csproj` | `net8.0-windows`, NUnit, FlaUI; no reference to their code; shares `ClickTestEvidence.cs` and `ClickTestWait.cs` with the demo app's tests |
| `TdiAppLocator.cs` | where the `.exe` is on the Target (`TDI_EXE` overrides it) |
| `TdiClickTestBase.cs` | stops a leftover instance, starts the app, waits for the dialog; after each test takes the screenshot `<method name>.png`, dumps the UI tree on failure, closes the app |
| `SignInDialog.cs` | the page object: finds elements by visible text, focuses the email box safely |
| `SignInClickTests.cs` | `[Category("Spec-77")]`, one test per Scenario: `AS_1_...` to `AS_4_...` |

Check that it compiles on the Mac: `dotnet build tests/Tdi.ClickTests/Tdi.ClickTests.csproj`.

### 7.9 Run them in the Inner loop

**Who:** agent.
**Why:** `clicktest run` builds `FrontDesk.sln` by default. Three variables point it at another project (`docs/run-command.md`). The app itself is not built by `clicktest`: it is already on the Target from 7.5.

**Do (Mac):** commit and push to a branch of this repo, then:

```sh
CLICKTEST_SOLUTION=tests/Tdi.ClickTests/Tdi.ClickTests.csproj \
CLICKTEST_PROJECT=tests/Tdi.ClickTests/Tdi.ClickTests.csproj \
CLICKTEST_FILTER='FullyQualifiedName~Tdi.ClickTests' \
./clicktest run --target ssh://agent@vm-appqapoc-01
```

**Expect:** exit 0 and four screenshots in `evidence/<run-id>/`, each showing the dialog in the state its Scenario names (run `20261206T220723Z-80a490f-l54v`: 4 of 4, about 10 seconds a test).

### 7.10 Fake the Outer loop

**Who:** agent.
**Why:** GitHub's hosted runner cannot build TDI: no access to its repo or its package feed, and no Build Tools. So the steps the workflow would do are done from the Mac, with the same tool, from the Inner loop run.

**Do (Mac):**

1. The evidence page, as in 4.3:

   ```sh
   run=evidence/<run-id>
   DOTNET_ROLL_FORWARD=Major dotnet run --project src/PrComment/PrComment.csproj -- \
     --repo phassle/App-QA-POC --spec 77 --click-tests-dir tests/Tdi.ClickTests \
     --trx "$run/test-results.trx" --evidence-dir "$run" \
     --run-label "Inner loop: run $(basename "$run") on vm-appqapoc-01" --page-only
   ```

2. Open the pull request. Link the app's Spec **without** `#` (for example `[Spec 77](https://github.com/phassle/App-QA-POC/issues/77)`) and mention `#40`, so the workflow's own comment stays on the demo app; with `#77` it would report all four TDI Scenarios as "No test", because CI does not run them.

3. The screenshots on their own branch, and the comment:

   ```sh
   pr=<pr-number>
   shots=$(mktemp -d) && cp "$run"/AS_*.png "$shots"/ && cd "$shots"
   git init -q -b "evidence-pr-$pr-tdi" && git add -A && git commit -q -m "TDI screenshots for #$pr"
   git push -q --force https://github.com/phassle/App-QA-POC.git "HEAD:refs/heads/evidence-pr-$pr-tdi"
   sha=$(git rev-parse HEAD) && cd -
   DOTNET_ROLL_FORWARD=Major dotnet run --project src/PrComment/PrComment.csproj -- \
     --repo phassle/App-QA-POC --pr "$pr" --spec 77 --click-tests-dir tests/Tdi.ClickTests \
     --trx "$run/test-results.trx" --screenshot-base-url "https://github.com/phassle/App-QA-POC/blob/$sha"
   ```

4. The cleanup workflow only deletes `evidence-pr-<n>`. Delete this branch by hand when the pull request closes: `git push origin --delete evidence-pr-<n>-tdi`.

**Expect:** `Posted the Scenario-results comment on #<n> for Spec #77.` and a comment with four passed rows and their screenshots (pull request #80).

---

## Part 8. Traps already found

| Symptom | Cause | Fix |
|---|---|---|
| VM "running", SSH does not answer | Tailscale on the VM logged out (key expired) | 3.1 "If not", then 2.5 |
| Green tests, every screenshot shows a Windows setup screen | first-logon privacy screen on top of the app | `bootstrap.ps1` now sets `DisablePrivacyExperience=1`; on an older VM set `HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE\DisablePrivacyExperience=1` and stop `WWAHost.exe` |
| A script over SSH stops after its first line, or quotes break | the SSH shell is Windows PowerShell 5.1 | send it with `infra/azure/run-on-target.sh` (`-EncodedCommand`) |
| `ssh-keygen -N ''` prints its usage | PowerShell 5.1 drops empty arguments | `Start-Process -ArgumentList '<one string>'` |
| `ssh agent@localhost` hangs on the Target | Windows' own `ssh.exe` | use Git Bash's `ssh` |
| `git clone` of a private repo does nothing | no Git credentials on the Target | `gh auth login`, then `gh repo clone` |
| Keys typed into the wrong window | UI Automation `SetFocus` did not move the keyboard focus | bring the window to the front, click, check the focused element (7.6) |
| `MSB3644` for v4.8 after installing the Developer Pack | winget installed 4.8.1 | install `--version 4.8` (7.4) |
| `MSB3822`/`MSB3823` | `dotnet build` and `.resx` with images | Visual Studio Build Tools (7.4) |
| `MSB3325` | password-protected strong-name key | `/p:SignAssembly=false` (7.5) |
| Small, hard-to-read screenshots | 1024x768 console session | `infra/azure/set-resolution.sh` (3.2) |
| No .NET 8 on the Mac | only .NET 10 installed | `DOTNET_ROLL_FORWARD=Major` in front of `dotnet run`/`dotnet test` |

More, with the reasons: `learnings/2026-12-06-agent-on-the-target.md`, `learnings/2026-12-06-tdi-build-on-the-target.md`, `docs/known-limitations.md`.
