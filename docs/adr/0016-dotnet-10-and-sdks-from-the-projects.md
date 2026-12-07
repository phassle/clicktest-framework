# .NET 10, and the Outer loop reads the SDKs from the project files

**Context.** The example app, its tests and `PrComment` targeted .NET 8, whose support ended on 2026-11-10 ([#94](https://github.com/phassle/clicktest-framework/issues/94)). Microsoft's [support policy page](https://dotnet.microsoft.com/en-us/platform/support/policy/dotnet-core), read on 2026-12-07, lists two supported releases: .NET 10 (long-term, released 2025-11-11, supported until 2028-11-14) and .NET 11 (short-term, released 2026-11-10, supported until the same day).

`click-test.yml` named its SDK in `dotnet-version`. An app on another SDK than `PrComment` had to add a second line there, and the installer said so. But `click-test.yml` is a framework file: once edited, every later install reports it as `kept` and stops updating it.

**Decision.**

- Every project targets .NET 10: `net10.0` for the logic, `PrComment` and their tests, `net10.0-windows` for the example app, its unit tests and the Click tests. The workflows, `bootstrap.ps1`, the tutorial and the doctor name .NET 10. No package version had to change: FlaUI 5.0 (built for .NET 8) and NUnit 4.6 run on .NET 10 as they are.
- Before `actions/setup-dotnet`, `click-test.yml` runs `lib/clicktest/dotnet-sdks.sh`. It reads the `TargetFramework` or `TargetFrameworks` of every `.csproj` in the repo and names one SDK per `netX.Y`, such as `10.0.x` and `8.0.x`. `setup-dotnet` installs them all. An app on another SDK edits nothing, and the workflow stays a framework file that updates.
- The installer's fallback framework, for an app whose `TargetFramework` is not `netX.Y-windows`, is `net10.0-windows`.

**Why.** .NET 10 is the long-term release: three years of support against the two of .NET 11, which ends on the same day. Reading the SDKs from the project files keeps one source of truth: the version a project targets is the version the runner installs, and moving the app to a new version is one change, not two.

**Measured (2026-12-07).**

- The Target `vm-appqapoc-01`: `choco install -y --no-progress dotnet-10.0-sdk`, the command `bootstrap.ps1` now runs, put 10.0.404 beside the 8.0.428 and 9.0.321 SDKs already there. No reboot. `./clicktest check` passed, and `./clicktest run` passed 12 of 12 Click tests.
- Another app, installed with the installer, its app on `net8.0-windows`: the installer run again as an update wrote `dotnet-sdks.sh` and updated `click-test.yml`, `PrComment` and the doctor, and left the app's own files alone. Its Outer loop named `10.0.x, 8.0.x`, passed, and posted the Scenario comment. With the app moved to `net10.0-windows` in the project files alone, it named `10.0.x` and passed again. The hosted `windows-2025` image already has both SDKs, so `setup-dotnet` downloaded neither; a version missing from the image has not been tried.

**Considered options**

- **.NET 11.** Newer, but a short-term release whose support ends with .NET 10's, so it buys nothing and moves sooner.
- **Keep the second line of `dotnet-version`.** The old way. It makes a framework file the person's own, and the next install stops updating it.
- **A key in `clicktest.config` naming the SDKs.** The installer could fill it in, but it is a second place to change when the app moves to a new version, and it can disagree with the project file.
- **`global.json`.** It pins the SDK that builds, but installs nothing, and the tests still need each target's runtime.
- **`PrComment` targeting several versions.** It would cover .NET 8 apps, not the next one.
