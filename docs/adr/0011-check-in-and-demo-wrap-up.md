# Check-in (AC3), and the demo's wrap-up

**Context.** [Ticket #52](https://github.com/phassle/clicktest-framework/issues/52) is the Spec's build
step 6 finishing touch: AC3 ("Check in a member"), plus the two things the demo is judged on
(Spec #40, "Done when") -- a second branch with a deliberate bug, red in both loops, left open
as the example, and written steps that let someone else repeat the whole demo from a Mac.

## AC3's decision logic and data access

**Decision.** `CheckInResolver.Resolve(MemberStatus, SubscriptionStatusResult)` is a pure
function (`src/FrontDesk.Core/CheckInResolver.cs`) over the same two already-built value types
AC1 and AC2 use -- no database, no clock -- following the exact split
[ADR 0005](0005-front-desk-data-source-and-ui-framework.md) and
`SubscriptionStatusResolver` already established. Member status is checked first: a Blocked or
Former member is denied with a member-shaped reason even when their subscription status would
also deny them (AS-11: Maria Ek, Blocked, with an *active* subscription, shows "Member is
blocked", not a subscription reason). `CheckInService` (`src/FrontDesk.Core/CheckInService.cs`)
is the thin orchestrator the pure resolver cannot itself be: it reads whether the member already
has a *granted* access event today (`MemberRepository.HasGrantedCheckInOn`, AC3: "A second
check-in of the same member on the same day is refused ... and nothing is recorded"), resolves
the subscription status and the check-in decision, and records the access event
(`MemberRepository.RecordAccessEvent`) for a granted or a denied outcome -- never for an
already-checked-in refusal.

**Why only a *granted* check-in blocks a second attempt.** The Spec's own wording ("a second
check-in ... is refused") is read as: once this member has actually been let in today, a further
attempt is refused outright; a *denied* attempt (wrong member or subscription status) is not a
check-in at all, so a later attempt the same day is evaluated fresh rather than treated as a
duplicate -- confirmed by a unit test (`CheckInServiceTests.A_denied_check_in_does_not_block_a_later_attempt_the_same_day`)
precisely because this is a reading of ambiguous wording the Spec's Scenarios do not themselves
settle (AS-12 only ever follows a *granted* first check-in).

**`MemberRepository` gets a second, ReadWrite-only connection string**, used by `RecordAccessEvent`
alone; every pre-existing read method (`GetAllMembers`, `GetSubscriptionsForMember`,
`GetFreezesForSubscriptions`) and the two new read methods
(`HasGrantedCheckInOn`, `GetLastGrantedCheckInDay`) keep the original ReadOnly connection
string unchanged. This keeps "a check-in writes to the test's own copy of the fixture, never to
the checked-in file" (Spec 40 acceptance criterion) a property of the *caller* (every Click test
and every unit test that writes uses its own temporary copy --
`tests/FrontDesk.ClickTests/Shared/FixtureDatabase.cs` and the new
`tests/FrontDesk.Core.Tests/TestFixtureDatabase.cs`), not something the class itself could
silently break by writing through the wrong connection -- the ReadOnly connection used by every
other method cannot write at all, even by accident.

**Considered options**

- **A single ReadWrite connection string for the whole class.** Rejected: every pre-existing
  read method would then be *able* to write to whatever file it was pointed at, including the
  checked-in fixture when `MemberRepositoryTests` opens it directly for its own (read-only)
  assertions -- nothing in that class's own code would stop a future change from writing there
  by mistake. Two connection strings make that impossible by construction, not just by
  convention.
- **A `CheckInService` that takes `MemberStatus`/`SubscriptionStatusResult` directly, pushing the
  repository calls into `FrontDeskForm` itself** (matching how `ShowSubscriptionStatusForSelection`
  already composes `MemberRepository` and `SubscriptionStatusResolver` directly, with no
  intermediate class). Rejected only for AC3: unlike AC2, AC3 also has to *write* (the access
  event) and make a guard decision based on *existing* data (today's granted check-ins), which is
  exactly the kind of multi-step, data-dependent orchestration worth naming and unit-testing on
  its own (`CheckInServiceTests`, against a temporary copy of the real fixture) rather than
  inlining into the form, where it could only be exercised by a Click test.

## The four Click tests

**Decision.** `FrontDeskWindow` (`tests/FrontDesk.ClickTests/FrontDeskWindow.cs`) gets
`CheckIn()`, `CheckInStatusText`/`WaitForCheckInStatus`, and `LastCheckInText`/`WaitForLastCheckIn`,
following ticket 34's pattern unchanged -- no new AutomationId convention, no new wait helper.
`AS_3_Check_in_a_member`, `AS_10_A_member_with_a_frozen_subscription_is_denied`,
`AS_11_A_blocked_member_is_denied` and `AS_12_A_second_check_in_on_the_same_day_is_refused`
(`tests/FrontDesk.ClickTests/FrontDeskClickTests.cs`) each select the Scenario's named member
first and wait for their subscription status to settle before invoking Check in, the same
cross-process-timing discipline AS-7/AS-8/AS-9 already needed (ticket 49).

**Measured here, against the real Target (`vm-appqapoc-01`), 2026-12-03.** `clicktest run`
(Inner loop, `ssh://agent@vm-appqapoc-01`) against this ticket's commit: exit code 0, all 12
Click tests in the project passed in 7 seconds, including all four this ticket adds
(`AS_3_Check_in_a_member`, `AS_10_A_member_with_a_frozen_subscription_is_denied`,
`AS_11_A_blocked_member_is_denied`, `AS_12_A_second_check_in_on_the_same_day_is_refused`) --
see the pull request's own Inner-loop record below. The Outer loop (the same Click tests on
GitHub's hosted runner) ran on the same commit via the pull request.

## The second deliberate-bug branch

**Decision.** A second deliberate bug, this time in check-in's own logic rather than the
trivial app's button handler (ticket 45's bug, long since retired along with the trivial app):
see the pull request linked from this ADR's "Demonstration" section below. Unlike ticket 45's
demo pull request (closed and its branch deleted once recorded), this one is **left open and
unmerged on purpose** -- the ticket's own acceptance criterion and the top-level instructions for
this ticket both say so, so that anyone visiting the repo later has a live, red example to look
at, not just a record of one that used to exist.

## Written demo steps

**Decision.** `docs/demo-steps.md`, a new file: the ticket's own "written steps let someone else
run the demo from start to finish from a Mac" -- distinct from [ticket 53](https://github.com/phassle/clicktest-framework/issues/53)'s
adoption guide (which is about adopting this repo's *approach* for a *different* app's own
Target and CI, Spec 40's "A team that adopts this"). This file only walks through running *this*
demo, as it already stands, against the already-provisioned Azure Target.

## The byte-identical check

**Decision.** `tests/repo/verify_skills_byte_identical.sh`: fetches `mattpocock/skills` at the
pinned commit `fe3b143d813e0d9f0b22531e4e4c5f239745d643` from `raw.githubusercontent.com` and
diffs it against both installed copies (`.agents/skills/<name>/SKILL.md`,
`.claude/skills/<name>/SKILL.md`) of `implement-spec` and `tdd`. Deliberately **not** named
`*_test.sh`, so `tests/run.sh` does not pick it up: it needs network access to a host outside
this repo's control, which the Spec's own Seam 4 (the Run command's contract: "demonstrated and
documented, not automated, because they need a real Target") already treats as the right call
for anything an ordinary `dotnet test`/`bash tests/run.sh` run should not be allowed to fail on
for a reason unrelated to this repo's own code.

**Measured here, 2026-12-03.** Both `implement-spec` and `tdd` are byte-identical (same sha256)
to `mattpocock/skills` at the pinned commit, for both installed copies -- the full output is in
this ticket's pull request description.

**Considered options**

- **Wiring it into `checks.yml`.** Rejected: `checks.yml` already depends on one external
  network call (downloading `actionlint`), but that failure mode is at least within GitHub's own
  infrastructure; a `raw.githubusercontent.com` rate limit or outage failing every push's checks
  job for a file this repo never touches would be a worse trade than running the check by hand
  when the skill files themselves might plausibly have changed (install time, or after any
  `skills-lock.json` update).
