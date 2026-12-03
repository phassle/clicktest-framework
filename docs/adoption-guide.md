# Adopting this for your own app

How to set up the same thing — a coding agent that runs real tests against a Windows
desktop app, in both an Inner loop and an Outer loop — for a different `.exe`. Six steps,
in the order you take them: a Target, the Run command, the first Click test, the Outer
loop, the agent, and the whole chain. Each step says what to do, what to copy from this
repo, and how to check that it worked.

This is not `docs/demo-steps.md` (that walks through running *this* repo's own demo as it
already stands) and it assumes no .NET and no GitHub Actions basics — only what is
specific to this approach.

## 1. A Target

**What to do.** Get a Windows machine with a Desktop session, reachable at an SSH
address, with .NET and git installed — the Target contract (`GLOSSARY.md`). Confirm your
organization's Windows licensing before you decide which Windows image to use: Windows 11
needs a qualifying per-user client licence (Microsoft 365 or Windows Enterprise/VDA E3/E5,
assigned to someone accountable for the subscription); without one, Windows Server with
the Desktop Experience needs no client licence at all and meets the contract just as well.

**What to copy.** `infra/azure/` as a whole: `create-vm.sh` (creates the resource group
and the machine), `bootstrap.ps1` (installs OpenSSH, .NET and git, turns on auto-logon,
turns off screen lock/sleep, adds the "disconnect to console" shortcut), and
`lib/reject-open-ssh-source.sh` (refuses an SSH source that means the whole internet).
None of it assumes this repo's app — only the Target contract. If you are not on Azure,
the contract is still the target to meet; only the scripts that provision it are
Azure-specific.

**How to check it worked.** `./clicktest check --target ssh://user@host` (`lib/clicktest/check.sh`):
read-only, reports the screen resolution and whether the Desktop session, .NET and git are
in place; fails below 1024×768.

**Choices this made for you:** the Target contract and its Readiness check, and the Windows
licence decision — see the choices table below.

## 2. The Run command

**What to do.** Build your app's own test project so `dotnet test` runs it, and give
`clicktest run` your Target. It builds whatever commit (or, in `local` mode, whatever
uncommitted checkout) you point it at, runs the tests through a Desktop-session scheduled
task, and brings back a screenshot and a UI tree dump per test.

**What to copy.** `clicktest` (the entry point) and all of `lib/clicktest/`, unchanged —
they know nothing about the front desk app, only about building and testing *a* .NET
project through a Target reached by `local` or `ssh://user@host[:port]`. The one thing
you supply is which test project to point it at (`RUN_CLICKTESTS_PROJECT` in
`lib/clicktest/run.sh` and `run_wrapper.ps1` — see `docs/known-limitations.md` for why it
targets one project directly rather than a whole solution).

**How to check it worked.** `clicktest run --target local` on the Target itself (no
scheduled task, no lock — the fastest way to see your project's own tests run at all);
then `clicktest run --target ssh://user@host` from your own machine, which exercises the
scheduled task, the fetch and the queue. The last line of output is always
`Evidence: evidence/<run-id>`, except on exit 5 (a wrong call); open
`evidence/<run-id>/<test name>.png` to see the app. See `docs/run-command.md` for every
exit code and `docs/flaky-click-test-policy.md` for how a test waits and why a failed one
is never retried.

**If more than one agent will share the Target:** nothing extra to do — the lock, the
wait-and-report message, the stale-lock takeover and the per-run folders are already in
`lib/clicktest/lock.sh` and run unconditionally in `ssh://` mode.

**Choices this made for you:** the Target's two modes, the exit codes, the Evidence
shape, and how several agents share one Target — see the choices table below.

## 3. The first Click test

**What to do.** Pick the test tool and the pattern your Click tests will follow, write
one page-object class per window, and bind each test to a Scenario by a naming
convention CI can check without extra tooling.

**What to copy.** The pattern, not the code: one page-object class per window (worked
example: `tests/FrontDesk.ClickTests/FrontDeskWindow.cs`), the only place that knows that
window's control ids and calls the UI Automation library; a test body in three parts
(`// Given`, `// When`, `// Then`) with no id, no library call and no wait of its own
(worked example: `tests/FrontDesk.ClickTests/FrontDeskClickTests.cs`'s
`AS_1_Search_for_a_member`); one shared base class that starts the app against its own
copy of a fixture, captures the Evidence and closes it
(`tests/FrontDesk.ClickTests/Shared/ClickTestBase.cs`); one polled-wait helper with named
limits and no sleeps, no retries (`tests/FrontDesk.ClickTests/Shared/ClickTestWait.cs`).
Also copy the `AutomationId` convention: the control's `Name`, `<Purpose><ControlType>` in
PascalCase, static and unique within its window, with rows in a grid or list found by
content, never by id — and the unit test that enforces it
(`tests/FrontDesk.UnitTests/AutomationIdRuleChecker.cs`).

**How to check it worked.** `clicktest run` passes with your first test green, and the
`AutomationId` unit test fails on an empty, default or duplicate name if you break the
convention on purpose.

**Choices this made for you:** the test tool and the Scenario-to-test binding, and the
`AutomationId` conventions — see the choices table below.

## 4. The Outer loop

**What to do.** Run the same tests on every pull request, pinned to a named runner image
(not `-latest`), and upload the Evidence so a reviewer can open it.

**What to copy.** `.github/workflows/front-desk-click-test.yml`'s shape: `runs-on:
windows-2025` (a named image, not `windows-latest`, so a move to a newer one is its own
deliberate pull request), `clicktest run --target local`, then
`actions/upload-artifact@v4` for the `evidence/` folder. If you also want a
Scenario-by-Scenario pull request comment, copy `src/PrComment.Core` and `src/PrComment`
(plain net8.0, no Windows dependency) and the workflow's last two steps — but read
`docs/known-limitations.md` first for what they still assume (one Click test project, no
comment pagination past 100 comments, and a text-based scan of your test source for its
`[Category]` attribute, because a TRX report carries no category information at all).

**How to check it worked.** Open a pull request; the Outer loop's check turns green (or
red, with Evidence linked) on the same commit the Inner loop already tested.

**Choices this made for you:** the hosted runner and the pinned image — see the choices
table below.

## 5. The agent

**What to do.** Give the coding agent a small, fixed set of scripts to look at the
running app before it writes a test, and a skill that tells it the standing rule: unit
tests first with TDD, then one Click test per Scenario.

**What to copy.** The four explore scripts' shape (`.agents/skills/click-test/scripts/`:
start/stop the app, screenshot it, dump its UI tree, act on one element by
`AutomationId`) and the `click-test` skill itself
(`.agents/skills/click-test/SKILL.md`), adjusted only for your app's launch arguments and
fixture. Point `AGENTS.md` at the skill with the standing rule — see this repo's own
`AGENTS.md` for the exact wording. Decide for yourself whether an MCP server is needed
only after an agent has tried to build one feature from nothing but the Scenario text and
these scripts; this repo's own trial (ADR 0010) found no gap the scripts did not already
close.

**How to check it worked.** An agent builds one Scenario it has not seen before, using
only the explore scripts and the Scenario's own wording — no element name supplied by a
person.

**Choices this made for you:** the skills, and whether an MCP server is needed — see the
choices table below.

## 6. The whole chain

**What to do.** Run one feature from a Spec to a merged pull request, with
`implement-spec` (unchanged) driving the agent, so the whole chain is proven end to end
rather than assembled from parts that were only tested in isolation.

**What to copy.** Nothing new — this step is the first five working together. Use
`spec-to-scenarios` (installed from `phassle/skills`, not written again per repo — see
[ADR 0002](adr/0002-how-a-spec-gets-its-gherkin.md)) to turn your own Spec's acceptance
criteria into Gherkin Scenarios with stable ids, substituting the Readiness check and your
app's launch arguments for its Playwright-worded Environment step by hand until
`docs/proposals/spec-to-scenarios-desktop.md`'s fixes land upstream.

**How to check it worked.** A real pull request, built by `implement-spec`, where the
Inner loop and the Outer loop both ran the same Click test and both turned green, with a
reviewer able to see the result per Scenario. Then break something on purpose and confirm
both loops turn red with Evidence that shows why — the proof that a green run means what
it claims.

**Choices this made for you:** that `implement-spec` is used unchanged, and which upstream
commit it is pinned to — see [ADR 0005 in the Spec's "The agent" section](https://github.com/phassle/App-QA-POC/issues/40)
and `tests/repo/verify_skills_byte_identical.sh`, the check that keeps it that way.

## Every choice, and its record

| Choice | What was chosen | Record |
|---|---|---|
| Both loops' run environments | Outer loop: GitHub's hosted Windows runner, pinned to `windows-2025`. Inner loop: a Windows 11 Target reached over SSH. The two differ on purpose; the risk is accepted and tracked (see known limitations). | [ADR 0001](adr/0001-test-tool-and-hosted-runner.md) |
| The test tool and the binding | FlaUI's UIA3 library, under NUnit. A Click test carries the NUnit category `Spec-<n>` and a method name starting with the Scenario id; CI matches on both, read from the test source (a TRX report carries no category of its own). | [ADR 0001](adr/0001-test-tool-and-hosted-runner.md), [ADR 0008](adr/0008-pr-comment-per-scenario.md) |
| The skills, and whether an MCP server is needed | A `click-test` skill plus four explore scripts (start/stop, screenshot, tree dump, act by `AutomationId`); no MCP server, a verdict reached only after an agent built one feature from the Scenario text alone. | [ADR 0009](adr/0009-click-test-pattern-and-explore-scripts.md), [ADR 0010](adr/0010-mcp-server-verdict-and-subscription-status-build.md) |
| The Target contract, its two modes, and the Readiness check | A Windows machine with a Desktop session, an SSH address, .NET and git. `local` (the caller is already on the Target) and `ssh://user@host[:port]` (fetched and built there). `clicktest check` is read-only and fails below 1024×768. | [ADR 0003](adr/0003-run-over-ssh.md), `docs/run-command.md` |
| The model for several agents on one Target | One lock file covering only the test step (not the build); a waiting run prints who holds it and gives up after a configurable wait; a stale lock is taken over; each run gets its own folder. | [ADR 0007](adr/0007-queue-lock-and-isolation.md) |
| The `AutomationId` conventions | The control's `Name`; `<Purpose><ControlType>` in PascalCase, static and unique within its window; rows in a grid or list found by content, never by id. | [ADR 0006](adr/0006-front-desk-automationid-conventions.md) |
| The Windows licence | Windows Server with Desktop Experience by default, needing no client licence. Windows 11 Enterprise only once a qualifying per-user licence (Microsoft 365 or Windows Enterprise/VDA E3/E5) is confirmed for the subscription. | [ticket #5](https://github.com/phassle/App-QA-POC/issues/5), `docs/research/windows-licence.md` (branch `research/windows-licence`), `infra/azure/HUMAN-CHECKLIST.md` |

## Known limitations

The full, running list is `docs/known-limitations.md` — read it before you adopt this;
every bullet names the ticket that found it. Two apply to any team that adopts this, not
only to this demo:

- **There is no video.** The screenshot at the end of every Click test and the UI
  Automation tree dump on failure are the Evidence. Video was decided out of scope for
  this Spec (see [ticket #16](https://github.com/phassle/App-QA-POC/issues/16) and the
  follow-up issues below); plan for it separately if your team needs it.
- **The Inner loop and the Outer loop run on different Windows versions** (Windows 11 in
  the Inner loop, Windows Server 2025 on the Outer loop's hosted runner). UI Automation
  parity between the two is unverified; a Click test can be green in one loop and red in
  the other. Accepted as a risk here; re-measure it for your own app rather than assuming
  it carries over.

Two more are specific to how far this repo's own demo got, not to the approach itself —
know these before you read this repo's "Done" as "finished":

- **[Ticket #42](https://github.com/phassle/App-QA-POC/issues/42)'s Azure Target has three
  acceptance checks still open**, each needing a person with Azure access following
  `infra/azure/HUMAN-CHECKLIST.md`: the create script rejecting a wide-open SSH source, a
  precondition broken on purpose, and delete-and-recreate giving a working Target again.
- **[Ticket #44](https://github.com/phassle/App-QA-POC/issues/44)'s live proof that
  `clicktest restore` reconnects a genuinely disconnected Remote Desktop session is still
  pending.** It needs a person with a Remote Desktop client, following
  `infra/azure/HUMAN-CHECKLIST-44.md`; until it is run, treat `clicktest restore` as
  unit-tested only for that path, not demonstrated against a real disconnect.

## Follow-up issues

What remains after this demo, each linked to [Spec #40](https://github.com/phassle/App-QA-POC/issues/40):

| Issue | What it tracks |
|---|---|
| [#15](https://github.com/phassle/App-QA-POC/issues/15) Aspire for starting the app and the backend | Parked; commented with this ticket's wrap-up, left open |
| [#16](https://github.com/phassle/App-QA-POC/issues/16) Recorder and review for click tests, like Xcode | Parked; this is the tracked follow-up for the missing video, commented, left open |
| [#17](https://github.com/phassle/App-QA-POC/issues/17) Parallel environments: one Windows machine per agent | Parked; commented with what the one-Target-and-a-queue demo showed, left open |
| [#18](https://github.com/phassle/App-QA-POC/issues/18) Survey the companies' real apps and how well they expose UI Automation | Parked; commented noting the likely next real app, left open |
| New: swap the front desk fixture for beefcake's real seed | The fixture is a mock, not beefcake's own seed (no read access to `Monterro-External/beefcake-platform` when it was built) — see [ADR 0005](adr/0005-front-desk-data-source-and-ui-framework.md) and `fixtures/front-desk/NOTE.md` |
| New: `PrComment`'s `FindSpec` should keep trying candidates | A pull request body that mentions an unrelated issue earlier in sort order than the real ticket makes the PR comment script fail outright instead of finding the right Spec — measured live on PR #59, not fixed; see `docs/known-limitations.md` |

The next real app this approach is likely to be adopted for is TimeXtender. Its repo was
not available to read while writing this guide, so this guide makes no claim about its
tech stack, its data access, or how well its UI exposes itself to UI Automation — treat
every choice above as a starting point to re-measure, not an assumption that carries over.
