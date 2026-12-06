# Does GitHub's hosted Windows runner give click tests an interactive desktop?

Research for issue 20, serving issue 4 ("Slice 1: one click test green in GitHub
Actions"). Vocabulary follows `GLOSSARY.md`: the machine a run executes on is the
**Target**; the automated GUI test is a **Click test**; what GitHub Actions runs on
every pull request is the **Outer loop**.

## The question

Does a job on GitHub's hosted `windows-latest` runner run in an interactive desktop
session, so that a **Click test** can start a windowed app and drive it through Windows
UI Automation? Also, with sources: the screen resolution of that session and whether it
can be set; public evidence of UI Automation tests (FlaUI, pywinauto, Appium) running on
hosted runners and their reported stability; and what a self-hosted runner needs to run
**Click tests** (run in the logged-in user session, not as a service).

## Short answer

- **Yes, verified**: GitHub-hosted Windows runners (the `windows-latest` family —
  currently `windows-2022` and `windows-2025`/`windows-2025-vs2026`) execute jobs in a
  genuinely interactive desktop session, not a headless or service session. This is
  confirmed directly by a GitHub Actions runner-images contributor's own investigation,
  and independently demonstrated by a real, first-party production CI pipeline (NVDA,
  the open-source screen reader) that runs real desktop UI Automation-dependent tests on
  these exact hosted runners today.
- **Screen resolution: unverified for current images.** GitHub does not document a
  resolution for Windows hosted runners anywhere found. One 2020-era community/vendor
  exchange about the then-current Windows Server 2016/2019 hosted agents mentions a
  default near 1024×768, but that concerns an older image family and tool, not today's
  `windows-2022`/`windows-2025` images, and no primary source gives a current figure or
  confirms whether it can be changed on Windows (unlike macOS, where GitHub's own
  `runner-images` maintainers documented a supported resize mechanism).
- **UI Automation framework evidence: partial.** No source found has FlaUI, pywinauto or
  WinAppDriver's own first-party repository running its own tests on a GitHub-hosted
  Windows runner — a real, verified gap, not proof either way. The strongest direct,
  first-party evidence that this class of testing works on hosted runners in production
  is NVDA's own CI, which runs desktop-interaction-dependent system tests on hosted
  `windows-2022`/`windows-2025-vs2026` runners, with maintainers tracking specific,
  real flakiness (a window-focus bug, first-run OS dialogs) as fixable rather than as
  evidence the approach doesn't work.
- **Self-hosted runner requirement: verified mechanism, corroborated practice.** A
  Windows service runs in the non-interactive "Session 0" and cannot exchange window
  messages with, or show UI on, any logged-on user's desktop — this is Microsoft's own,
  documented explanation, unchanged since Windows Vista. GitHub's own docs describe how
  to install the self-hosted runner as a service but do not discuss desktop/GUI access
  either way. The practical conclusion — do not install the runner as a service; instead
  launch it interactively (`run.cmd`) inside a real, logged-on session, typically kept
  alive with autologon — follows from Microsoft's Session 0 documentation and is
  corroborated (not sourced) by vendor/community setup guides for this exact scenario.

## Verified facts

### Hosted `windows-latest`-family runners run a real interactive desktop

A GitHub `actions/runner-images` contributor investigated a report that the
`windows-11-arm` hosted image looked non-interactive, and found the opposite:

> We ran your exact stack plus lower-level probes on both images, and the session is
> actually interactive on `windows-11-arm` — `UserInteractive=True`, it's on the
> interactive window station (`WinSta0`), and your form realizes and is the
> active/focused window of its own UI thread.
>
> The real difference is **foreground**, not interactivity: on ARM the process can't
> take the system foreground (`SetForegroundWindow` fails) ... This isn't
> image-configurable ... so it's a Windows-on-Arm / WinForms activation behavior below
> the image layer, nothing actionable in `runner-images`.
— [actions/runner-images#14049, comment](https://github.com/actions/runner-images/issues/14049#issuecomment-5217338266)

The original reporter had already noted, in the same issue, that the identical repro
"does work on `windows-latest`" — i.e. the x64 hosted image this ticket is about — and
only failed on the ARM image, for the unrelated foreground-focus reason above.
— [actions/runner-images#14049 (issue body)](https://github.com/actions/runner-images/issues/14049)

Independently, NVDA (`nvaccess/nvda`), a real, widely-used open-source screen reader,
runs its own "system tests" job directly on hosted Windows runners in its production
CI/CD workflow. Its workflow sets:

```
defaultRunner: 'windows-2025-vs2026'
supportedRunners: '["windows-2022", "windows-2025-vs2026"]'
```

and its `systemTests` job runs `runs-on: ${{ matrix.runner }}` across both, executing
`ci/scripts/tests/systemTests.ps1` against tags including `installer`, `startupShutdown`,
`symbols`, `browseableMessage` and several Chrome-accessibility suites — tests that only
make sense, and only pass, if NVDA (a real screen reader) is reading a real, focused,
on-screen application through the accessibility tree of an active desktop session. The
workflow even carries a maintainer's code comment documenting a specific, real desktop
quirk on one hosted image:

> A bug exists with Windows 2022 notepad that prevents NVDA from focusing it. This
> causes our symbol pronunciation and browseable message tests to fail on this runner.
— [nvaccess/nvda, `.github/workflows/testAndPublish.yml`, lines 30–37 and 519–531 (commit `b36dde7`)](https://github.com/nvaccess/nvda/blob/b36dde798cf58d063f7b72e67456e71bfa66e4d4/.github/workflows/testAndPublish.yml#L30-L37)

That is direct, first-party, currently-running evidence that hosted `windows-2022` and
`windows-2025`-family runners support real window focus, real application launch, and a
real accessibility/UI-tree — exactly what Click tests also need — with a maintainer
treating a specific focus glitch as a known, scoped bug (excluded from only two test
suites on one runner version) rather than a sign that the desktop isn't real.

A related, still-open `runner-images` issue shows the same thing from the rough edges:
GUI system tests on hosted `windows-11-arm` hit a genuine Windows first-run "OOBE"
privacy-settings screen stealing focus — a problem that can only occur on a real,
rendering, interactive desktop — and GitHub's own image team is actively working to
suppress it:

> @LeonarddeR Yes, working on getting it in the next iteration.
— [actions/runner-images#14069, comment by `pbk8s` (GitHub, Dec 2026)](https://github.com/actions/runner-images/issues/14069#issuecomment-4445231970)

### Screen resolution

No resolution figure is given anywhere in GitHub's own documentation. GitHub's
"About GitHub-hosted runners" page does not mention display, desktop or resolution at
all, and gives no hardware specs (CPU/RAM/storage) for the standard Windows runner
either — it only states that hosted Windows and Linux runners run "on virtual machines
in Azure" and points to `actions/runner-images` for installed *software*.
— [About GitHub-hosted runners, docs.github.com](https://docs.github.com/en/actions/using-github-hosted-runners/about-github-hosted-runners/about-github-hosted-runners)

The only resolution figure found anywhere in `actions/runner-images` is from a 2020
issue about the then-current Windows Server 2016/2019 hosted agents (shared between
Azure Pipelines and GitHub Actions at the time), where a community member reported:

> Or maybe any workaround to get a different resolution than the default 1028x768
— [actions/runner-images#629, comment](https://github.com/actions/runner-images/issues/629)

A GitHub-side contributor on that same thread confirmed a real bug in the
resolution-setting *tool* at the time and shipped a fix within days, but no comment in
that thread gives an authoritative resolution value, and the thread is about Windows
Server 2016/2019 images, not today's `windows-2022`/`windows-2025`.
**This figure must be treated as unverified for the current hosted images** — it was not
found restated anywhere for Windows Server 2022 or 2025, and no official source documents
it. (For comparison, GitHub's maintainers *do* document a supported, maximum resolution
and a live resize mechanism for the **macOS** hosted runners —
[actions/runner-images#393](https://github.com/actions/runner-images/issues/393) — which
makes the complete silence on the Windows side, across both docs and the issue tracker,
notable rather than merely an oversight by this research.)

No source found documents whether Windows hosted-runner resolution can be changed at
all; no analog to the macOS `vmware-resolutionSet` tool was found for Windows hosted
images.

### Public evidence of FlaUI, pywinauto and WinAppDriver (Appium) on hosted runners

Checked each project's own first-party repository directly, as the primary source for
its own tooling:

- **FlaUI** (`FlaUI/FlaUI`) has no GitHub Actions workflow beyond issue templates and a
  funding file; its actual CI is defined in `appveyor.yml`, running on AppVeyor's own
  `Visual Studio 2022` image, not a GitHub-hosted runner.
  — [FlaUI/FlaUI, `appveyor.yml` (commit `2bca6d5`)](https://github.com/FlaUI/FlaUI/blob/2bca6d59c19344d73e8649e6173b484ed75bd357/appveyor.yml)
- **WinAppDriver** (`microsoft/WinAppDriver`) has no `.github/workflows` directory at
  all — its repository carries no CI configuration found.
- **pywinauto** (`pywinauto/pywinauto`) does have GitHub Actions workflows
  (`atspi_test.yml`, `codeql.yml`, `macos.yml`, `qt_linux_test.yml`, as of 2026-12-02),
  but none of them exercises its Windows `uia`/`win32` backend on a Windows runner —
  only a Linux accessibility (`atspi`) backend and macOS/Qt paths are tested in its own
  CI.

**None of the three tools' own first-party repositories currently demonstrate their own
Windows UI Automation path running on a GitHub-hosted Windows runner.** This is a real,
verified absence of evidence, not evidence of absence: all three repos either predate
easy GitHub Actions Windows GUI support, made an independent CI-vendor choice (FlaUI),
or simply don't exercise that path in their own suite (pywinauto, WinAppDriver). It means
this ticket cannot point to the tool authors' own CI as proof of stability, and that gap
should be stated plainly rather than guessed over.

The clearest first-party evidence that *this class* of test (driving a real window,
reading its real accessibility tree, on a hosted Windows runner) works in production is
NVDA's CI, detailed above. It is not FlaUI/pywinauto/WinAppDriver itself, but it exercises
the same underlying OS mechanism (`UIAutomationCore`/MSAA through a live, focused window)
that all three tools rely on, under real CI load, with real, specifically-diagnosed
flakiness (the Windows-2022 Notepad focus bug; the Windows-11-arm first-run OOBE dialog)
that GitHub and NVDA's maintainers treat as scoped, fixable bugs rather than as a sign
hosted runners can't do this at all.

### What a self-hosted runner needs for Click tests

Microsoft's own explanation of why a Windows service cannot show or interact with a
logged-on user's desktop, unchanged since Windows Vista:

> Running services and user applications together in Session 0 poses a security risk ...
> [Vista] isolates services in Session 0 and makes it non-interactive ... The only
> supported interactive window station, WinSta0, holds the keyboard, mouse, and display.
> Session 0 is non-interactive, so it has no access to the user's display ... Messages
> can only be sent between processes that are on the same desktop.
— [Application Compatibility: Session 0 Isolation, Microsoft Tech Community](https://techcommunity.microsoft.com/blog/askperf/application-compatibility---session-0-isolation/372361)

GitHub's own docs describe installing/configuring the self-hosted runner as a Windows
service (via the configuration script, managed afterwards through the Services app or
PowerShell), but say nothing about desktop or GUI access, for or against:
— [Configure the application, docs.github.com](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/configure-the-application)

Put together, the conclusion follows directly and is not itself written down by
GitHub: a self-hosted Windows runner configured as a service runs in Session 0 and can
never show a window or exchange UI Automation/window messages with a real desktop, so a
runner meant to run Click tests must instead be left unconfigured as a service and
started interactively (`run.cmd`), inside a real, logged-on user session — in practice
kept alive across reboots/disconnects with a tool such as Sysinternals Autologon, since
disconnecting the console/RDP session would otherwise end the interactive session the
runner depends on.

**Not a GitHub source — corroboration only:** this same practical setup (skip the
"install as a service" step; auto-logon; launch the runner from inside that session) is
independently described by vendor/community guides written for exactly this situation —
Canonical's own guide for running GUI-dependent (WSL/Store-app) GitHub runner jobs on
Azure, and CloudBees's knowledge base for interactive-desktop agent steps — but these are
third-party corroboration, not primary GitHub documentation, and are cited here only to
show the practice is a known, named pattern rather than invented for this ticket:
- [Run your own WSL GitHub workflow for Ubuntu on Azure, Ubuntu/Canonical](https://ubuntu.com/wsl/docs/latest/howto/run-workflows-azure/)
- [KBEC-00037 — Running steps that require an interactive Windows desktop on the agent machine, CloudBees](https://docs.cloudbees.com/d/kb-360033194871)

## What stayed unverified

- The exact screen resolution (and whether it is changeable) of the current
  `windows-2022`/`windows-2025` hosted runner desktop session. No primary source gives a
  current figure; the only number found (~1024×768) is a 2020 community report about an
  older, now-superseded image family.
- Direct, first-party evidence of FlaUI, pywinauto or WinAppDriver's own test suite
  running — successfully or not — on a GitHub-hosted Windows runner. Each tool's own
  repository was checked directly and none demonstrates this.
- A quantified stability/flake rate for UI Automation tests on hosted runners. The
  evidence found (NVDA's CI) shows specific, named, scoped flakiness being actively
  fixed, not a measured pass rate.
- Whether GitHub has ever stated, anywhere official, that hosted Windows runners are
  interactive by design/intent (as opposed to this being demonstrable but undocumented
  behavior, confirmed informally by a runner-images contributor and by observed
  third-party CI usage).

All sources above were reachable at the time of writing; none were inaccessible.

## Sources

- [actions/runner-images#14049 — issue and contributor comment confirming interactive desktop (`WinSta0`, `UserInteractive=True`) on hosted runners](https://github.com/actions/runner-images/issues/14049)
- [actions/runner-images#14069 — real first-run OOBE dialog interfering with GUI system tests on a hosted runner, GitHub actively fixing it](https://github.com/actions/runner-images/issues/14069)
- [actions/runner-images#629 — 2020-era hosted Windows agent default resolution report (unverified for current images)](https://github.com/actions/runner-images/issues/629)
- [actions/runner-images#393 — documented, supported resolution control for macOS hosted runners (contrast with Windows' silence)](https://github.com/actions/runner-images/issues/393)
- [nvaccess/nvda, `.github/workflows/testAndPublish.yml` — production system tests running on hosted `windows-2022`/`windows-2025-vs2026` runners (commit `b36dde7`)](https://github.com/nvaccess/nvda/blob/b36dde798cf58d063f7b72e67456e71bfa66e4d4/.github/workflows/testAndPublish.yml)
- [FlaUI/FlaUI, `appveyor.yml` — FlaUI's own CI runs on AppVeyor, not GitHub Actions (commit `2bca6d5`)](https://github.com/FlaUI/FlaUI/blob/2bca6d59c19344d73e8649e6173b484ed75bd357/appveyor.yml)
- `microsoft/WinAppDriver` — repository has no `.github/workflows` directory (checked via GitHub API, 2026-12-02)
- `pywinauto/pywinauto`, `.github/workflows/` — existing workflows (`atspi_test.yml`, `codeql.yml`, `macos.yml`, `qt_linux_test.yml`) do not exercise the Windows `uia`/`win32` backend (checked via GitHub API, 2026-12-02)
- [About GitHub-hosted runners, docs.github.com — no hardware/display specs documented for Windows runners](https://docs.github.com/en/actions/using-github-hosted-runners/about-github-hosted-runners/about-github-hosted-runners)
- [Configure the application, docs.github.com — self-hosted runner service installation, no GUI/desktop discussion](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/configure-the-application)
- [Application Compatibility: Session 0 Isolation, Microsoft Tech Community — why a Windows service cannot interact with a user desktop](https://techcommunity.microsoft.com/blog/askperf/application-compatibility---session-0-isolation/372361)
- [Run your own WSL GitHub workflow for Ubuntu on Azure, Canonical — corroboration of the "don't run as a service" pattern](https://ubuntu.com/wsl/docs/latest/howto/run-workflows-azure/)
- [KBEC-00037, CloudBees — corroboration of running interactive-desktop steps outside a service](https://docs.cloudbees.com/d/kb-360033194871)
