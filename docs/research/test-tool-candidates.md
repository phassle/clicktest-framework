# Test tool candidates: FlaUI, pywinauto and the Appium successors compared

Research for [issue #21](https://github.com/phassle/clicktest-framework/issues/21), serving
[Slice 1](https://github.com/phassle/clicktest-framework/issues/4). Part of the
[wayfinder map](https://github.com/phassle/clicktest-framework/issues/19).

## Question

Which of FlaUI, pywinauto and Appium's Windows drivers can drive a **Click test**
against a WinForms or WPF app on .NET 8+ through Windows UI Automation (UIA), and
how do they compare on: maintenance, how they find elements by `AutomationId`, how
they wait for elements, how they capture **Evidence** (screenshots, UI tree dumps,
video), what must be installed on the **Target**, and which fits a .NET app whose
tests an agent writes.

All claims below are followed by the primary source they came from. A **Note on
naming** up front: the ticket title says "Appium successors" and names
`appium-wincore-driver` specifically (not a guess — this is the real, current name).
`appium-windows-driver` is the *old*, now-deprecated Appium driver that proxies to
Microsoft's unmaintained WinAppDriver; its own README names **two** successors,
`appium-wincore-driver` (official, from the Appium project) and **NovaWindows**
(third-party, from Automate The Planet). Both are covered below as "the Appium
successors."

---

## FlaUI (.NET)

**What it is:** An in-process .NET library (not a client/server driver) that wraps
Microsoft's UI Automation API (UIA2 via `System.Windows.Automation`, or UIA3 via the
native COM UIA interfaces), for Win32, WinForms, WPF and UWP apps.
Source: [github.com/FlaUI/FlaUI](https://github.com/FlaUI/FlaUI) (README).

**Maintenance / latest release:** Active. Repo last pushed 2026-08-13, 254 open
issues, MIT licensed. Latest tagged release is **v5.0.0** (2025-02-25); previous
major releases v4.0.0 (2022-09-25) and v3.2.0 (2020-07-17).
Source: `gh api repos/FlaUI/FlaUI` and `gh api repos/FlaUI/FlaUI/releases`
(GitHub API, 2026-12-02).

**.NET 8 support (verified):** The `FlaUI.Core` 5.0.0 NuGet package's `.nuspec`
declares dependency groups for `.NETFramework4.8`, `net6.0-windows7.0` **and
`net8.0-windows7.0`**, each with a `frameworkReference` to
`Microsoft.WindowsDesktop.App.WindowsForms`.
Source: `https://api.nuget.org/v3-flatcontainer/flaui.core/5.0.0/flaui.core.nuspec`
(NuGet, the package's own manifest).

**Finding by `AutomationId`:** Every element exposes a `ConditionFactory`. Call
`FindFirstChild`/`FindFirstDescendant` with `ConditionFactory.ByAutomationId("someId")`,
e.g. `parent.FindFirstChild(cf => cf.ByAutomationId("someId"))`.
Source: FlaUI wiki, [Searching](https://github.com/FlaUI/FlaUI/wiki/Searching).

**Waiting:** Since FlaUI 2.0.0, `Find*` no longer retries automatically — you wrap
lookups in the static `Retry` class: `Retry.WhileNull`, `WhileNotNull`, `WhileTrue`,
`WhileFalse`, `WhileEmpty`, `WhileException`, or the generic `While`, each with
`timeout`/`interval`/`ignoreException` options, returning a `RetryResult` (run time,
iteration count, last exception).
Source: FlaUI wiki, [Retry](https://github.com/FlaUI/FlaUI/wiki/Retry).

**Screenshots and UI tree dump:** The static `Capture` class takes screenshots —
`Capture.Screen()`, `Capture.Element(element)`, `Capture.ElementRectangle(...)`,
`Capture.Rectangle(...)` — each returning a `CaptureImage` saved with `.ToFile(path)`;
overlays (mouse cursor, info header/footer) can be composited in.
For browsing/dumping the live element tree there is no built-in text-dump API in
FlaUI itself; the companion GUI tool **FlaUInspect**
([FlaUI/FlaUInspect](https://github.com/FlaUI/FlaUInspect)) shows the tree
interactively and can find controls by `AutomationId`, `Name`, `ClassName`,
`ControlType` or XPath — useful for a human authoring tests, not for an agent
grabbing a tree dump as evidence at run time. Low-level tree walking is available via
UIA's `TreeWalker` (`GetControlViewWalker`/`GetContentViewWalker`/`GetRawViewWalker`),
but FlaUI provides no pre-built "dump whole tree to text" helper.
Source: FlaUI wiki, [Capturing](https://github.com/FlaUI/FlaUI/wiki/Capturing) and
[TreeWalker](https://github.com/FlaUI/FlaUI/wiki/TreeWalker); FlaUInspect README.

**What must be installed on the Target:** Nothing beyond the matching .NET runtime/
SDK for the test project (the library links against the OS's built-in UIA COM
interfaces or `System.Windows.Automation`, both of which ship with Windows) — no
separate server or driver process. You choose UIA2 or UIA3 per the app ("UIA2 is
managed only and does not work well with WPF"; "UIA3 works great for WPF... can have
some bugs with WinForms").
Source: FlaUI README.

**Video:** Yes, experimentally. The `VideoRecorder` class pipes captured frames to a
local `ffmpeg.exe` (which it can fetch via `VideoRecorder.DownloadFFMpeg`) to produce
an H.264 video, with configurable framerate/quality and a per-frame capture callback.
Source: FlaUI wiki, [Capturing](https://github.com/FlaUI/FlaUI/wiki/Capturing).

---

## pywinauto (Python)

**What it is:** An in-process Python library over UIA (`backend="uia"`, the modern
backend, default on Windows) or the older Win32 `backend="win32"` (MSAA/raw Win32 —
weaker on WPF).
Source: [github.com/pywinauto/pywinauto](https://github.com/pywinauto/pywinauto)
(README); [docs](https://pywinauto.readthedocs.io/en/latest/).

**Maintenance / latest release:** Active. Repo last pushed 2026-11-08, 525 open
issues, BSD-3-Clause. Latest release is **1.0.0b1** ("Linux, macOS, WPF and Qt/QML
Backends and Refactoring", 2026-10-15) — a beta that, notably, **drops Python 2.7
support**, makes `uia` the Windows default backend, and adds new **beta-quality
backends**: a dedicated Windows **"wpf" backend (with DLL injection)**, plus Linux
`atspi`, macOS `ax`, and Qt5/Qt6 backends. Previous stable was 0.6.9 (2025-01-06).
Source: `gh api repos/pywinauto/pywinauto/releases` and the 1.0.0b1 release notes
(GitHub API, 2026-12-02).

**Finding by `AutomationId`:** `find_element`/`find_elements`/`find_window`/
`find_windows` all accept an `auto_id` keyword, documented as "Elements with this
automation id (for UIAutomation elements)".
Source: pywinauto docs,
[`pywinauto.findwindows`](https://pywinauto.readthedocs.io/en/latest/code/pywinauto.findwindows.html).

**Waiting:** `WindowSpecification.wait(wait_for, timeout=None, retry_interval=None)`
waits for one or more space-separated states — `exists`, `visible`, `enabled`,
`ready` (visible+enabled), `active` — defaulting to
`pywinauto.timings.Timings.window_find_timeout`/`window_find_retry`, raising
`pywinauto.timings.TimeoutError` on timeout; `wait_not(...)` is the inverse.
Source: pywinauto docs,
[`pywinauto.application`](https://pywinauto.readthedocs.io/en/latest/code/pywinauto.application.html).

**Screenshots and UI tree dump:** `control.capture_as_image(rect=None)` returns a
PIL image (`Pillow` is an optional dependency "to make screenshots"). For the UI
tree, `WindowSpecification.print_control_identifiers(depth=None, filename=None)`
(alias `print_ctrl_ids`) prints identifiers for a control and all its descendants to
a given depth (or the whole subtree), de-duplicating repeated names (`"Edit"`,
`"Edit2"`, ...) — a direct, built-in text dump of the tree, which FlaUI lacks.
Source: pywinauto docs,
[`pywinauto.base_wrapper`](https://pywinauto.readthedocs.io/en/latest/code/pywinauto.base_wrapper.html)
and [`pywinauto.application`](https://pywinauto.readthedocs.io/en/latest/code/pywinauto.application.html).

**What must be installed on the Target:** Python plus the `pywinauto` package and
its dependencies `pywin32`, `comtypes`, `six`, optionally `Pillow` for screenshots
(`pip install pywinauto` or `conda install -c conda-forge pywinauto`) — nothing else;
no separate automation server.
Source: pywinauto docs (installation section).

**Video:** Not documented anywhere in the official docs, README or CHANGES; no
screen-recording API exists in the library. **(Unverified beyond "not found in
primary sources" — absence of a feature is hard to prove conclusively from docs
alone, but nothing in the README, docs site or release notes mentions it.)**

**WPF on .NET 8 — a caveat:** pywinauto's long-standing `uia` backend already talks
to WPF apps through standard Windows UI Automation (no .NET-version dependency,
since UIA is an OS-level COM API). The *new* 1.0.0b1 "wpf" backend using **DLL
injection** is a different, additional mechanism, explicitly marked **beta quality**
as of this release — worth flagging as not yet production-proven.
Source: pywinauto 1.0.0b1 release notes (as above).

---

## Appium successors to WinAppDriver: `appium-wincore-driver` and NovaWindows

Both replace the deprecated `appium-windows-driver`, which itself is a thin proxy to
Microsoft's `WinAppDriver` server — a server Microsoft has not maintained for years
and which only speaks the legacy JSONWP protocol, making it incompatible with Appium
4+. Both run as a normal Appium driver (client sends W3C WebDriver commands over
HTTP to a local Appium server), so tests can be written in any Appium client
language (Python, Java, JS, C#, ...), not just .NET.
Source: `appium/appium-windows-driver` README
(`raw.githubusercontent.com/appium/appium-windows-driver/master/README.md`).

### appium-wincore-driver (official Appium project)

**Maintenance / latest release:** Very active — repo pushed **2026-12-01**, the day
before this research, with releases **v6.0.0** (2026-12-01), v5.0.1 (2026-12-01),
v5.0.0 (2026-11-29) in rapid succession; 6 open issues. Developed and supported by
VeriSoft. Compatible with Appium 4 (major version 4.0.0+) or Appium 3 via the `3.x`
line. npm `engines` require Node `^22.22.2 || ^24.15.0 || >=26.0.0`.
Source: `gh api repos/appium/appium-wincore-driver` + `/releases`; npm registry
(`registry.npmjs.org/appium-wincore-driver/latest`); project README
(`github.com/appium/appium-wincore-driver`).

**What it is:** Does **not** need WinAppDriver — it talks to Windows UI Automation
directly via a "built-in .NET UI Automation server spawned per session." Supports
UWP, WinForms, WPF, Win32 and Internet Explorer. Its README table claims advantages
over WinAppDriver including XPath 2.0 evaluated in-process, access to RawView
elements, MSAA grid content (DevExpress/DataGridView/VB6/Delphi), keyboard-layout-
independent text input, and WebView2/Chrome/Edge automation via CDP.
Source: project README.

**Finding by `AutomationId`:** Locator strategy `accessibility id` ("matches the
element's AutomationId exactly," used "without any locale formatting," recommended
as "the fastest and most stable strategy" whenever present), with a `~` shorthand
(e.g. `~ServersGrid`) in clients that support it. Other strategies: `id` (RuntimeId),
`name`, `class name`, `tag name` (ControlType/LocalizedControlType),
`css selector`, `-windows uiautomation` (raw UIA condition expressions), `xpath`
(XPath 2.0 over the page source).
Source: project docs,
[Locator Strategies](https://appium.github.io/appium-wincore-driver/latest/reference/locator-strategies/).

**Waiting:** Element-level implicit/explicit wait is standard WebDriver protocol
behavior (`POST /session/:id/timeouts`, client-side explicit waits), inherited from
the W3C WebDriver spec rather than documented as a wincore-specific feature; the
driver-specific docs instead cover session-startup timing capabilities. **(Not
independently confirmed for this driver specifically — flagging as unverified; the
docs site has no dedicated "waits" page, and I could not fetch its Capabilities
reference page to check for a wincore-specific implicit-wait capability.)**

**Screenshots and UI tree dump:** Page source / UI tree is obtained the standard
WebDriver way via `driver.page_source`. A dedicated screenshot command was not found
documented on the parts of the docs site I could reach (standard WebDriver
`GET /session/:id/screenshot` should apply as for any Appium driver, but this is
inferred from the WebDriver protocol, not confirmed in this driver's own docs).
**(Unverified: screenshot support inferred, not directly documented.)**

**What must be installed on the Target:** Windows, an interactive/unlocked desktop
session (UI Automation and input synthesis need a live desktop — this rules out
running headless/locked), Node.js in the stated range for the Appium server itself.
Unlike the old driver, **no Developer Mode, no WinAppDriver install, no
`APPIUM_WAD_PATH`** are needed.
Source: project docs,
[Migration from appium-windows-driver](https://appium.github.io/appium-wincore-driver/latest/guides/migration-from-appium-windows-driver/).

**Video:** Yes. `windows: startRecordingScreen` / `windows: stopRecordingScreen`,
carried over from the old driver's naming but with renamed/new arguments (`videoFps`
replacing `fps`; new `outputPath` and `audioInput` options).
Source: project docs, Migration guide (as above).

### NovaWindows (`appium-novawindows-driver`, Automate The Planet)

**Maintenance / latest release:** Active — repo pushed 2026-10-24, latest release
**v1.5.0** (2026-10-24), 23 open issues. Third-party (Automate The Planet), not part
of the Appium org. The project's own docs describe it as **"still in its early
stages,"** with features possibly missing or changing, and a move to a .NET-based
backend "planned" (i.e., not yet done as of this writing — it currently uses a
PowerShell backend).
Source: `gh api repos/AutomateThePlanet/appium-novawindows-driver` + `/releases`;
project README (`github.com/AutomateThePlanet/appium-novawindows-driver`).

**Finding by `AutomationId`:** Same `accessibility id` locator strategy mapping to
`AutomationId` in `inspect.exe`, plus `name`, `class name`, `id` (RuntimeId),
`tag name` (LocalizedControlType), `xpath` (XPath 1.0 — a step behind wincore's
XPath 2.0), and `windows uiautomation` conditions.
Source: project README.

**Waiting:** Not documented as an element-wait feature; the timing settings found
(`delayBeforeClick`, `delayAfterClick`, `durationMs`) apply to mouse gestures, not
to element lookup. **(Unverified beyond what the README states — no explicit-wait
or implicit-wait documentation found.)**

**Screenshots and UI tree dump:** `driver.page_source` returns the UI tree (shown in
an example). No dedicated screenshot command documented on the page fetched.
**(Unverified: screenshot support not found documented.)**

**What must be installed on the Target:** Windows 10 or later. Uses a **PowerShell
backend** and, per its own README, "should not require Developer Mode or other
software." Supports UWP, WinForms, WPF and Win32 ("Classic Windows"). WebView
automation can auto-download ChromeDriver/EdgeDriver, or you can point it at a local
driver executable. Targets Appium 2/3 explicitly ("not compatible with Appium 1");
compatibility with Appium 4 was not confirmed in what I read.
Source: project README.

**Video:** Yes. `windows: startRecordingScreen` / `windows: stopRecordingScreen`,
using a **bundled** FFmpeg (no reliance on a system-PATH FFmpeg, unlike the old
`appium-windows-driver`). Output as base64 or uploaded to a remote path.
Source: project README.

**A further unverified item:** a conference talk referenced from the README,
["Reviving Windows App Automation: NovaWindows Driver for Appium 2"](https://automatetheplanet.com/reviving-windows-app-automation-novawindows-driver-for-appium-2)
(and a linked YouTube video), is cited by the maintainers as a deeper source on
design rationale (e.g. UIA RawView exposure) but was **not fetched/watched** as part
of this research — treat any claims traced only to that talk as unverified here.

---

## Comparison table

| | FlaUI | pywinauto | appium-wincore-driver | NovaWindows |
|---|---|---|---|---|
| Language / model | In-process .NET lib | In-process Python lib | Appium driver (any client language) | Appium driver (any client language) |
| Maintained? | Active (v5.0.0, 2025-02) | Active (v1.0.0b1 beta, 2026-10) | Very active (v6.0.0, 2026-12-01) | Active (v1.5.0, 2026-10-24), "early stages" |
| Official / 3rd-party | Official FlaUI project | Official pywinauto project | Official Appium org | 3rd-party (Automate The Planet) |
| `.NET 8` target confirmed | Yes (`net8.0-windows7.0` in nuspec) | N/A (Python) | N/A (Node.js server; drives any app) | N/A (Node.js server; drives any app) |
| Find by `AutomationId` | `ConditionFactory.ByAutomationId` | `auto_id=` kwarg | `accessibility id` strategy (`~id`) | `accessibility id` strategy |
| Wait helper | `Retry.While*` family | `.wait()`/`.wait_not()` with named states | Standard WebDriver timeouts (driver-specific waits unverified) | Not documented |
| Screenshot API | `Capture.Screen/Element/Rectangle` | `capture_as_image()` | Inferred (standard WebDriver), unverified | Not documented |
| UI tree dump | No built-in text dump (FlaUInspect GUI only) | `print_control_identifiers()` | `driver.page_source` | `driver.page_source` |
| Target install | Matching .NET runtime only | Python + pywinauto + deps | Node.js server; live unlocked desktop; no WinAppDriver/Dev Mode | Windows 10+; PowerShell-based, "no extra software" per README |
| Video recording | Yes, experimental (`VideoRecorder` + ffmpeg.exe, caller-provided) | Not found | Yes (`windows: start/stopRecordingScreen`) | Yes (bundled FFmpeg) |

## Recommendation

For a **WinForms or WPF app on .NET 8+, whose Click tests an agent writes**, **FlaUI**
fits best:

- It is the only candidate confirmed by its own package manifest to target
  `net8.0-windows7.0` directly — the test project and the app under test can share
  the same .NET 8 runtime, with no extra server process, no WinAppDriver, and no
  separate language runtime (Python/Node) to install on the **Target**.
- It gives first-class `AutomationId` lookup and explicit, composable waits
  (`Retry.While*`) in the same C# the app itself is likely written in, which keeps
  a single-language stack the agent can read and write without switching models.
- It covers both required **Evidence** types the map cares about: screenshots
  natively, and video experimentally (same approach the Appium successors use:
  piping frames to `ffmpeg`), at the cost of no built-in textual UI-tree dump
  (the gap is FlaUInspect, a GUI tool, not an API).

The two Appium successors (`appium-wincore-driver`, NovaWindows) are the right choice
if the project ever needs a single click-test suite that spans multiple platforms
through one client API (their broader Appium ecosystem), or needs
`appium-wincore-driver`'s WebView2/Chrome/Edge-via-CDP hybrid automation. For a
.NET-only demo app, they add a Node.js server hop and an extra protocol layer
(WebDriver over HTTP) the in-process FlaUI does not need. Between the two,
`appium-wincore-driver` is the stronger of the two Appium options: official Appium
project, faster release cadence, no WinAppDriver dependency, XPath 2.0 and RawView
access; NovaWindows describes itself as "early stage" with a backend migration still
"planned."

pywinauto is a credible second choice if the test-writing agent must be Python
(e.g. to match an existing Python-only tooling stack) — it has an explicit,
long-standing `uia` backend that already targets WPF/WinForms through UI Automation,
plus a convenient `print_control_identifiers()` tree dump FlaUI lacks — but its most
WPF-specific improvement (the DLL-injection `wpf` backend) is brand-new beta code
in a `1.0.0b1` pre-release, and it has no documented video-recording path.

## Unverified / could not confirm

- `appium-wincore-driver`: whether it documents an element-level implicit wait
  capability distinct from standard WebDriver timeouts, and whether it documents a
  dedicated screenshot command — the relevant reference pages on its docs site
  (`reference/commands/`, `reference/capabilities/`) either 404'd or were not reached
  in this pass.
- NovaWindows: explicit-wait/implicit-wait behavior and a dedicated screenshot
  command — not found in the README fetched; Appium 4 compatibility not confirmed
  (the README only asserts Appium 2/3).
- NovaWindows: claims attributed only to the linked conference talk/video
  ("Reviving Windows App Automation...") were not independently verified — that
  source was not fetched.
- pywinauto: no video-recording capability was found in the docs, README, or
  release notes; this is reported as "not found," which is not the same as a
  confirmed absence.
- FlaUI: whether UIA3's "can have some bugs with WinForms applications" (the
  README's own wording) materializes against this project's actual WinForms/WPF
  demo app — this can only be settled by trying it, per the map's own rule that
  run-only questions are settled by building the slice, not by further research.

## Sources consulted (primary)

- https://github.com/FlaUI/FlaUI (README, via GitHub API and raw content)
- https://github.com/FlaUI/FlaUI/wiki/Searching
- https://github.com/FlaUI/FlaUI/wiki/Retry
- https://github.com/FlaUI/FlaUI/wiki/Capturing
- https://github.com/FlaUI/FlaUI/wiki/TreeWalker
- https://github.com/FlauTech/FlaUInspect (README)
- https://api.nuget.org/v3-flatcontainer/flaui.core/5.0.0/flaui.core.nuspec
- https://www.nuget.org/packages/FlaUI.Core/5.0.0
- https://github.com/pywinauto/pywinauto (README, releases, via GitHub API)
- https://pywinauto.readthedocs.io/en/latest/ (overview)
- https://pywinauto.readthedocs.io/en/latest/code/pywinauto.findwindows.html
- https://pywinauto.readthedocs.io/en/latest/code/pywinauto.base_wrapper.html
- https://pywinauto.readthedocs.io/en/latest/code/pywinauto.application.html
- https://github.com/appium/appium-windows-driver (README)
- https://github.com/appium/appium-wincore-driver (README, releases, via GitHub API)
- https://appium.github.io/appium-wincore-driver/latest/getting-started/
- https://appium.github.io/appium-wincore-driver/latest/guides/migration-from-appium-windows-driver/
- https://appium.github.io/appium-wincore-driver/latest/reference/locator-strategies/
- https://registry.npmjs.org/appium-wincore-driver/latest
- https://github.com/AutomateThePlanet/appium-novawindows-driver (README, releases, via GitHub API)
- https://registry.npmjs.org/appium-novawindows-driver/latest

All repository metadata (push dates, release tags, issue counts) was pulled live
via `gh api` on 2026-12-02 and reflects that date.
