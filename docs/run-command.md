# The Run command

`clicktest run` is the one command that builds the code and runs the Click tests, in both loops (Spec #40, "The Run command"; decided in [ticket #27](https://github.com/phassle/App-QA-POC/issues/27); built in [ticket #43](https://github.com/phassle/App-QA-POC/issues/43) for `ssh://` mode and [ticket #45](https://github.com/phassle/App-QA-POC/issues/45) for `local` mode).

```
clicktest run [--target <local|ssh://user@host[:port]>] [--timeout <seconds>]
```

## Naming the Target

The Target comes from `--target`, falling back to the `CLICKTEST_TARGET` environment variable. The parameter wins when both are set. There is no configuration file, and there is no default: the outer loop workflow always passes `--target local` explicitly.

```bash
export CLICKTEST_TARGET=ssh://agent@your-target-host
clicktest run
```

## The two modes

| | `local` | `ssh://user@host[:port]` |
|---|---|---|
| Code that is tested | The caller's checkout as it is, uncommitted changes included | The caller's current commit, fetched on the Target |
| Preconditions | None | The commit must be pushed, the working tree must be clean |
| Desktop session | The caller is already in one, so no scheduled task | Reached through a scheduled task created for the run |
| How the build and test run | Directly: `dotnet restore`/`dotnet build`/`dotnet test` in the caller's own checkout | Over SSH: the commit is sent with `git archive`, built over a plain SSH command, then tested through the scheduled task (see [ADR 0003](adr/0003-run-over-ssh.md)) |
| Evidence | Written straight to `evidence/<run-id>/` | Written to a per-run folder on the Target, then copied back to `evidence/<run-id>/` |

Both modes run the same test files, the same test filter (only the Click tests; the unit tests need no Desktop session and are not part of this seam — see the Spec's "Testing Decisions"), and leave Evidence in the same shape, so a reviewer reading the Evidence from a pull request (outer loop, `local`) cannot tell it apart from a developer's own run (inner loop, `ssh://`).

`local` mode is for a Windows machine only: the caller must already be on the Target, in a Desktop session, with .NET and git installed. It is what the outer loop workflow uses on GitHub's hosted Windows runner, and what a developer on a Windows PC uses to test their own machine.

## What it returns

| Exit code | Meaning |
|---|---|
| 0 | Every Click test passed |
| 1 | At least one Click test failed |
| 2 | The build failed |
| 3 | The Target is not ready or cannot be reached (`ssh://` mode only; `local` mode has no probe of its own to fail) |
| 4 | Timeout |
| 5 | The call is wrong: no Target given, a malformed address, a malformed `--timeout`, or (`ssh://` only) an unpushed commit or a dirty working tree |

The last line of output is always `Evidence: evidence/<run-id>`, for every exit code except 5 (no run started). `--timeout` overrides the 10-minute default, in seconds.

## Evidence

Every run, in both modes, leaves its Evidence in the caller's own checkout under `evidence/<run-id>/`. The folder is gitignored. The run id is the UTC start time, the short commit hash (or `nogit` in `local` mode when the checkout is not a git repository) and four random characters, e.g. `20261202T101500Z-6c57b30-a3f9`.

```
evidence/<run-id>/
  build-output.log     the restore/build output
  output.log           the test output
  exit-code            "exit-code: <n>", the same number clicktest run exited with
  test-results.trx     the TRX test report
  <test name>.png      the app at the end of the test, pass or fail
  <test name>.tree.txt the UI Automation tree, only when the test failed
  timeout.png          the desktop, only on a timeout (exit 4)
```

The test project writes the per-test files itself (`tests/TrivialApp.ClickTests/Shared/ClickTestBase.cs`): it learns the folder from the `CLICKTEST_EVIDENCE_DIR` environment variable, which `clicktest run` sets, so the capture is identical in both modes.

**In practice, the screenshot and the tree dump can also show up a second time, nested.** vstest's own TRX attachment handling (`TestContext.AddTestAttachment`) sometimes relocates the file it is handed into its own results-directory attachment folder (observed live on the hosted runner while building ticket #45; not always, and not reproduced the same way twice against the Target). `clicktest run` never discards whatever lands there: both modes copy that folder back under `evidence/<run-id>/` as well, so the files named above are always present, sometimes alongside a `<machine-name>_<run-id>/In/<guid>/...` folder holding a second copy of the same screenshot or tree dump. Harmless, just not perfectly flat; see `docs/known-limitations.md`.

## Try it

From a Mac, against a Target reachable over SSH:

```bash
export CLICKTEST_TARGET=ssh://agent@your-target-host
./clicktest run
```

On a Windows machine, against the checkout you are standing in (what the outer loop workflow also runs):

```bash
./clicktest run --target local
```

See `docs/flaky-click-test-policy.md` for how a Click test waits and why a failed one is never retried, and `docs/known-limitations.md` for what is not proven yet.
