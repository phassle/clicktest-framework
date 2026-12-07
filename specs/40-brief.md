# Brief: Spec 40, front desk check-in

A snapshot for whoever writes the Click tests. The Spec on the issue holds the agreed Scenarios; refresh this file when the Spec changes.

## 1. Outcome and state

- **Expected outcome:** agreed Gherkin for the front desk app's three features, saved in the Spec.
- **Destination:** [Spec: click test demo for the front desk app, from a Spec to a green pull request](https://github.com/phassle/clicktest-framework/issues/40), id 40. There is no separate source ticket.
- **Publication:** saved on the issue on 2026-12-02 and read back: 12 Scenarios, one `## Scenarios` section.
- **Readiness:** ready for implementation. Not ready for a planner: the front desk app and its fixture do not exist yet; see section 5.
- **Skill fit (ticket 51):** this brief was refreshed against `docs/agents/issue-tracker.md` and `docs/agents/domain.md`, and against a dry walk-through of `spec-to-scenarios` for a desktop Spec. See `docs/adr/0002-how-a-spec-gets-its-gherkin.md` for the full walk-through and `docs/proposals/spec-to-scenarios-desktop.md` for the upstream fix this surfaced.

## 2. Story, criteria and decisions

Front desk staff find a member, see whether their subscription is valid, and check them in.

Added by `spec-to-scenarios`. They sharpen user stories 47 to 49. Every expected result is judged on "today", which a Click test sets with `--today`.

**AC1: Search for a member**

- Search matches any part of the member's name and ignores case. The matches are listed sorted by name.
- The list includes every member, whatever their member status. Each row shows the member status: Active, Blocked or Former.
- An empty search does not search. The app shows "Enter a name to search".
- A search with no matches shows "No members found".

**AC2: See a member's subscription status**

- For the selected member the app shows exactly one subscription status. With several subscriptions, the first row that applies wins.

  | Shown | When |
  |---|---|
  | Active | A subscription is active and no freeze covers today |
  | Frozen | A subscription is active and a freeze covers today |
  | Cancelling, ends `<date>` | A subscription is being cancelled and its end date is today or later |
  | No active subscription | Everything else |

**AC3: Check in a member**

- A check-in is granted only when the member status is Active and the subscription status is Active or Cancelling. The app then shows "Checked in".
- Otherwise it is denied and the app shows "Check-in denied:" with the reason: "Member is blocked", "Member has left", "Subscription is frozen" or "No active subscription".
- Both a granted and a denied check-in are recorded as an access event with the source `front_desk`, the result and the reason.
- A second check-in of the same member on the same day is refused with "Already checked in today", and nothing is recorded.

**The cast.** The fixture's date is 2026-01-15. After the seed, the fixture gets five fixed members that the Scenarios name:

| Member | Member status | Subscription |
|---|---|---|
| Anna Lindqvist | Active | Active |
| Erik Holm | Active | Active, with a freeze that covers 2026-01-15 |
| Sara Nyberg | Active | Being cancelled, ends 2026-01-31 |
| Johan Berg | Active | None |
| Maria Ek | Blocked | Active |

**Rules covered by unit tests, not by a Click test**

- AC1: the matches are sorted by name.
- AC2: which subscription wins when a member has several; a cancelled or pending subscription gives "No active subscription"; a subscription being cancelled whose end date has passed gives "No active subscription".
- AC3: a check-in is denied for a member with no active subscription and for a former member; a granted and a denied check-in each record an access event with source `front_desk`, the result and the reason; a refused second check-in records nothing.

**Terms.** *Member status* (Active, Blocked, Former) and *subscription status* (Active, Frozen, Cancelling, No active subscription) are different things and are both in `GLOSSARY.md`, with *check-in*.

## 3. Gherkin

Copied exactly from the Spec.

```gherkin
Feature: Front desk check-in

  # Covers: AC1
  @Spec-40 @search @happy
  Scenario: AS-1 Search for a member
    Given the front desk app is open on 2026-01-15
    When the staff member searches for "lind"
    Then the results include "Anna Lindqvist" with the member status "Active"

  # Covers: AC2
  @Spec-40 @subscription @happy
  Scenario: AS-2 See a member's subscription status
    Given the front desk app is open on 2026-01-15
    And the staff member has searched for "Anna Lindqvist"
    When the staff member selects "Anna Lindqvist"
    Then the subscription status shows "Active"

  # Covers: AC3
  @Spec-40 @checkin @happy
  Scenario: AS-3 Check in a member
    Given the front desk app is open on 2026-01-15
    And the staff member has selected "Anna Lindqvist"
    When the staff member checks the member in
    Then the app shows "Checked in"
    And the last check-in for "Anna Lindqvist" shows "2026-01-15"

  # Covers: AC1
  @Spec-40 @search @error
  Scenario: AS-4 An empty search asks for a name
    Given the front desk app is open on 2026-01-15
    When the staff member searches without typing a name
    Then the app shows "Enter a name to search"
    And the results are empty

  # Covers: AC1
  @Spec-40 @search @negative
  Scenario: AS-5 A search with no matches says so
    Given the front desk app is open on 2026-01-15
    When the staff member searches for "zzzz"
    Then the app shows "No members found"
    And the results are empty

  # Covers: AC1
  @Spec-40 @search @edge
  Scenario: AS-6 A blocked member appears in the search
    Given the front desk app is open on 2026-01-15
    When the staff member searches for "Maria Ek"
    Then the results include "Maria Ek" with the member status "Blocked"

  # Covers: AC2
  @Spec-40 @subscription @edge
  Scenario: AS-7 A freeze that covers today shows as frozen
    Given the front desk app is open on 2026-01-15
    And the staff member has searched for "Erik Holm"
    When the staff member selects "Erik Holm"
    Then the subscription status shows "Frozen"

  # Covers: AC2
  @Spec-40 @subscription @edge
  Scenario: AS-8 A subscription being cancelled shows its end date
    Given the front desk app is open on 2026-01-15
    And the staff member has searched for "Sara Nyberg"
    When the staff member selects "Sara Nyberg"
    Then the subscription status shows "Cancelling, ends 2026-01-31"

  # Covers: AC2
  @Spec-40 @subscription @edge
  Scenario: AS-9 A member without a subscription shows none
    Given the front desk app is open on 2026-01-15
    And the staff member has searched for "Johan Berg"
    When the staff member selects "Johan Berg"
    Then the subscription status shows "No active subscription"

  # Covers: AC3
  @Spec-40 @checkin @error
  Scenario: AS-10 A member with a frozen subscription is denied
    Given the front desk app is open on 2026-01-15
    And the staff member has selected "Erik Holm"
    When the staff member checks the member in
    Then the app shows "Check-in denied: Subscription is frozen"

  # Covers: AC3
  @Spec-40 @checkin @error
  Scenario: AS-11 A blocked member is denied
    Given the front desk app is open on 2026-01-15
    And the staff member has selected "Maria Ek"
    When the staff member checks the member in
    Then the app shows "Check-in denied: Member is blocked"

  # Covers: AC3
  @Spec-40 @checkin @regression
  Scenario: AS-12 A second check-in on the same day is refused
    Given the front desk app is open on 2026-01-15
    And "Anna Lindqvist" has already been checked in today
    When the staff member checks "Anna Lindqvist" in again
    Then the app shows "Already checked in today"
```

## 4. Coverage

| Criterion | Click test Scenarios | Unit-level rules |
|---|---|---|
| AC1 | AS-1, AS-4, AS-5, AS-6 | Sort order of the matches |
| AC2 | AS-2, AS-7, AS-8, AS-9 | Which subscription wins; pending, cancelled and expired cases |
| AC3 | AS-3, AS-10, AS-11, AS-12 | Denied for no subscription and for a former member; what an access event records; a refused second check-in records nothing |

- **Excluded:** the Spec's other 50 user stories (Run command, Target, queue, skills, guide). They are not app behaviour, and the Spec's testing decisions cover them.
- **Open red cards:** none.
- **Ticket mapping:** no implementation tickets exist yet. `/to-tickets` assigns the `Covers:` lines. Proposed: member search covers AS-1, AS-4, AS-5, AS-6; subscription status covers AS-2, AS-7, AS-8, AS-9; check-in covers AS-3, AS-10, AS-11, AS-12.

## 5. Environment

For a desktop Spec, this step reads as the Readiness check and the app's
launch arguments, not Playwright configuration, a seed test or a `webServer`
command (ticket 51's finding; see the ADR). Checked against the current repo
state:

| Item | State | Evidence |
|---|---|---|
| App | Missing | The trivial app (`src/TrivialApp`) exists and is green in both loops, but the front desk app itself (search, subscription status, check-in) is not built yet. Its launch arguments are fixed by the Spec: `--database <path> --today <date>`. |
| Accounts | Not applicable | The app has no sign-in. Authentication is out of scope in the Spec. |
| Data | Missing | The fixture database and its five-member cast do not exist yet. Isolation is designed: each Click test runs against its own copy of the fixture. |
| Outside services | Not applicable | The app talks only to a local SQLite file. |
| Start state | Partial | `--database` and `--today` are specified but not yet implemented by any app. There is no seed test as such: the per-test fixture copy, started through the Click test base class, takes that role. |
| Readiness (`clicktest check`) | Built, not yet run against a live Target for this Spec | `lib/clicktest/check.sh` implements the Readiness check end to end (read-only; reports ready/not-ready and the reason). `infra/azure/` can provision a Target. Neither has been exercised for the front desk app, because it does not exist yet. |
| Target (`clicktest run`) | Not yet implemented | The Run command's `ssh://` mode is tickets 43/44, still open. `clicktest check` alone cannot carry Click tests to a Target yet. |

Each missing or partial item is already an implementation step in the Spec's
build order (steps 2 and 4).

## 6. CI contract

Taken from the Spec. None of it is built yet, so there is no evidence pipeline today.

- One NUnit test per Scenario, with the category `Spec-40` and a method name that starts with the Scenario id, such as `AS_1_Search_for_a_member`. CI matches on the category and the id prefix, **not** on the full title.
- The tags in the Gherkin (`@search`, `@happy` and so on) are for readers. No runner selects on them.
- Evidence per test: a screenshot always, a UI tree dump on failure, and the TRX report for the run. There is no video and no trace.
- The pull request comment shows one row per Scenario with its Given/When/Then, result and Evidence link.

## Request for the test writer (for later)

Blocked until the front desk app, the fixture and a Target exist, and until
the `click-test` skill this request names is built
([ticket 48](https://github.com/phassle/clicktest-framework/issues/48), not started).

```text
Write the Click tests for Spec 40 from specs/40-brief.md, following the click-test skill.
Recheck the Spec on https://github.com/phassle/clicktest-framework/issues/40 and refresh the brief if its
Scenarios changed.
Write one test per Scenario on your ticket's Covers: line. Give it the category Spec-40 and a
method name that starts with the Scenario id.
Follow the Scenario line by line under // Given, // When and // Then, without changing an expectation.
Find elements by AutomationId through the window's page object. Wait on conditions, never sleep.
Start the app against its own copy of the fixture with --today 2026-01-15.
List newly discovered requirement gaps separately for a product decision.
```
