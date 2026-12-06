# A real app on the Target: building TimeXtender Data Integration (2026-12-06)

The first try of the same flow on an app that is not ours: TimeXtender Data Integration (TDI), a large WinForms app (`DataManager.sln`, 71 projects, 70 of them `net48`). Goal: build it from source on the Target `vm-appqapoc-01`, start it in the Desktop session, and see whether Click tests can drive it. Result: it builds and starts; without a login only its Sign In dialog can be tested. The Scenarios for that dialog are in [`experiments/tdi/sign-in.feature`](../experiments/tdi/sign-in.feature).

**Their code stays theirs.** Nothing from the TDI repo is copied into this repo, and nothing is pushed to theirs.

## Setup, in order (to redo it on a new Target)

1. **A GitHub account with access.** The repo is `TxEngineering/timeXtender-saas-data-integration`; `phassle` has no access, the account `per-hassle_tix` has. Log it in on the Target with `gh auth login` (device code, works over SSH). `gh` keeps both accounts; switch with `gh auth switch -u <account>`, and switch back to `phassle` afterwards, because the active account is also the one App-QA-POC work on the Target uses.
2. **Clone it read-only** into `C:\Source\timeXtender\timeXtender-saas-data-integration` (the `C:\Source\<owner>\<repo>` layout), then block pushing in that clone:
   `git remote set-url --push origin NO-PUSH-read-only-clone`. Fetching still works.
3. **Their private NuGet feed.** A classic personal access token with only `read:packages`, made by the person who owns the account, added from the home folder (not inside a repo):
   `dotnet nuget add source https://nuget.pkg.github.com/TxEngineering/index.json -n TxEngineering -u per-hassle_tix -p <token>`.
   On Windows the password is encrypted; `--store-password-in-clear-text` is only for macOS and Linux. Let the owner type the token in their own SSH session, so it never passes through the agent. After that, `dotnet restore DataManager.sln` passes.
4. **.NET Framework 4.8 Developer Pack, exactly 4.8.** `winget install Microsoft.DotNet.Framework.DeveloperPack_4` installs 4.8.1 by default, and `net48` projects still fail with `MSB3644` (reference assemblies for v4.8 not found). Install it again with `--version 4.8`; both then sit under `Reference Assemblies\Microsoft\Framework\.NETFramework`.
5. **Visual Studio Build Tools 2022**, because `dotnet build` cannot build it: `.resx` files with images fail with `MSB3822`/`MSB3823`, and fixing that means changing their projects. Installed unattended over SSH:
   `winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Workload.ManagedDesktopBuildTools --add Microsoft.Net.Component.4.8.TargetingPack --includeRecommended"`.
   It took about 15 minutes. The Target had 91.6 GB free before.
6. **Build without strong-name signing.** `TimeXtenderStrongName.pfx` is password-protected (`MSB3325`). A local test build does not need it, and turning it off changes nothing in their repo:
   `MSBuild.exe DataManager.sln /restore /p:Configuration=Debug /p:SignAssembly=false /m`, with MSBuild from `C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin`. About 7 minutes on the `Standard_D4s_v5`.
7. **The app:** `DataManager\bin\x64\Debug\timeXtender.exe` (window title "Timextender Data Integration"). Started in the Desktop session through a scheduled task with `/it`, like `clicktest` does.

## What the app looks like to UI Automation

- **It starts behind a sign-in.** A "Get Started" dialog with "Sign In", an Email field and a "Sign in" button covers the main window, which is disabled. Signing in opens a browser to an identity provider, which a Click test cannot finish. Testing past it needs a test account (asked for, 2026-12-06).
- **No usable `AutomationId`s.** Every id is a number: the control's window handle, new on every start. The controls have no `Name` set in WinForms, so UI Automation falls back to the handle. A Click test has to find elements by their visible text (`Name`) and by where they sit (the Email box is the sibling after the "Email:" label). That breaks on a text change or a translation. The `AutomationId` convention in [the adoption guide](../docs/adoption-guide.md) (a `Name` on every control, checked by a unit test) would be the first thing to bring to their code.
- **Buttons and text boxes are `Pane`**, not `Button` and `Edit`; the class name (`WindowsForms10.BUTTON...`, `WindowsForms10.EDIT...`) tells them apart. The Email box has no `ValuePattern`, so typing means a real click and keys.
- **Menus and the toolbar** have names ("File", "Edit", ..., "Build Information - Development", "Debug"); the toolbar buttons have none.

## Traps (do not repeat)

- **`AutomationElement.SetFocus()` did not move the keyboard focus** into the dialog while another window (Windows Terminal) was in front. `SendKeys` then typed into Windows Terminal instead. No Enter was sent, so nothing ran, but a Click test that types must first bring the window to the front (`SetForegroundWindow`), click the field, and check that `AutomationElement.FocusedElement` is the field before it types.
- **winget's default version is not always the one the build needs** (4.8.1 vs 4.8, above). Check the folder the error names, not only winget's "Successfully installed".
- **`dotnet build` errors are not the real errors** for an old WinForms solution: after the targeting pack it failed on resources, after Build Tools on signing, and only then did the real compile run. Each layer hid the next one.
- **`OEM.Tests` does not compile with signing off**, because it uses OEM's internals through `InternalsVisibleTo` with a public key. A test project only; the app is not affected.
