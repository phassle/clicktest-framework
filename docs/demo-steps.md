# Running the demo

Written steps to run this demo from start to finish, from a Mac, so someone other than the
agent that built it can repeat it (Spec #40, "Done when": "The demo can be run from start to
finish from a Mac, and the written steps can be repeated by someone else."). This is not the
adoption guide ([ticket #53](https://github.com/phassle/App-QA-POC/issues/53)): that is about
setting the same thing up for a *different* app; this is only about running *this* repo's demo
as it already stands.

## 1. Prerequisites

- A Mac (or any machine with bash, git and the .NET 8 SDK).
- The [GitHub CLI](https://cli.github.com/), signed in (`gh auth status`) with access to this
  repo.
- An SSH address for a Target -- a Windows machine meeting the Target contract (GLOSSARY.md):
  a Desktop session, .NET and git installed. Either:
  - use an existing one (ask whoever runs this repo for the address, usually
    `ssh://agent@vm-appqapoc-01`), or
  - create one yourself: see `infra/azure/README.md` (needs an Azure subscription, a Windows 11
    licence check and an SSH key -- no secret goes in this repo, so follow that README's own
    "Create" section on your own machine).

## 2. Clone and check out

```bash
git clone https://github.com/phassle/App-QA-POC.git
cd App-QA-POC
git checkout spec-40-click-test-demo   # or main, once this Spec's work has merged there
```

## 3. Run the tests that need no Target

These need only the .NET 8 SDK, nothing Windows-specific, and run on a Mac:

```bash
bash tests/run.sh
dotnet test tests/FrontDesk.Core.Tests/FrontDesk.Core.Tests.csproj
dotnet test tests/PrComment.Core.Tests/PrComment.Core.Tests.csproj
```

All should pass. This is the logic behind the forms (search, subscription status, check-in) and
the pull request comment script, both built with TDD -- see `README.md`'s "Where things are".

## 4. Point at your Target

```bash
export CLICKTEST_TARGET=ssh://agent@<your-target-host>
./clicktest check
```

This is the Readiness check: read-only, reports the screen resolution, and says `Target is
ready.` or names what is wrong. Fix whatever it names (see `docs/known-limitations.md` and
`infra/azure/HUMAN-CHECKLIST.md`) before continuing.

## 5. Run the Click tests from your Mac (the Inner loop)

```bash
./clicktest run
```

Builds your current commit on the Target and runs every Click test there. The last line names
the Evidence folder, e.g. `Evidence: evidence/20261203T014639Z-7c4f74e-ztni`. Open
`evidence/<run-id>/<test name>.png` to see a screenshot of the app at the end of each test; see
`docs/run-command.md` for every exit code and what the rest of the Evidence folder holds.

## 6. Open a pull request (the Outer loop)

```bash
git checkout -b my-demo-run
git commit --allow-empty -m "Run the demo"
git push -u origin my-demo-run
gh pr create --draft --base spec-40-click-test-demo --title "My demo run" --body "Running the demo end to end."
```

GitHub's hosted Windows runner runs the same Click tests (`clicktest run --target local`), and a
comment appears on the pull request with one row per Scenario -- its id, its Given/When/Then,
whether it passed, and a link to its Evidence (screenshot and, on failure, the UI Automation
tree dump). See `docs/adr/0008-pr-comment-per-scenario.md` for how that comment is built.

## 7. See the deliberate-bug counter-example

Two pull requests are kept open on purpose, as proof the tests fail for the right reason rather
than always turning up green:

- A bug in the trivial app's own click handler (ticket #45) -- see
  `docs/adr/0004-flaky-click-test-policy.md` for what it showed; that demo's own branch and
  pull request were closed once recorded, since the trivial app itself was later retired.
- A bug in check-in's own logic (ticket #52) -- left open and unmerged: see this ticket's pull
  request, linked from the comment on [Spec #40](https://github.com/phassle/App-QA-POC/issues/40).
  Both the Inner loop and the Outer loop are red on it, with a screenshot that shows why.

## 8. What this does not prove

See `docs/known-limitations.md` for the full running list -- in short: the Inner loop's Target
(Windows 11) and the Outer loop's hosted runner (Windows Server 2025) are different Windows
versions, the front desk app's fixture database is a mock rather than beefcake's own seed, and a
handful of paths (a disconnected Desktop session, a real 24-hour-old run folder) are unit-tested
only, not demonstrated live, for reasons each entry explains.
