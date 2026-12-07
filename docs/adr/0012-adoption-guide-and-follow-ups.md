# Adoption guide's shape, the follow-up issues, and the parked issues' disposition

**Context.** [Ticket #53](https://github.com/phassle/clicktest-framework/issues/53) is the Spec's
build step 7: the adoption guide, the known limitations in one list, follow-up issues for
what remains, and the four parked issues (#15–#18) updated or closed. The Spec itself
already settled the guide's shape ("one file, ordered as six steps... A table of choices,
the known limitations and the follow-up issues come after the steps" — Spec #40,
"Evidence and records"; [ticket #39](https://github.com/phassle/clicktest-framework/issues/39)),
so this ADR only records what this ticket itself had to decide: where the guide lives,
which choices get a link to an existing ADR versus a ticket with no ADR of its own, and
what happens to each of the five pieces of unfinished business the user named directly
(the mock fixture, video, the `clicktest restore` live proof, ticket #42's open checks,
and the next real app).

## Where the guide lives

**Decision.** `docs/adoption-guide.md`, alongside the Spec's other `docs/` files, not at
the repo root and not merged into `README.md`.

**Why.** The Spec calls it "one file" with its own six-step shape, distinct in purpose
from `README.md` (what this repo is) and `docs/demo-steps.md` (how to run *this* demo, not
how to adopt the approach — ADR 0011 already drew that line when `demo-steps.md` was
written). `docs/adr/`, `docs/run-command.md`, `docs/known-limitations.md` and
`docs/flaky-click-test-policy.md` already live in `docs/`; putting the guide there keeps
every Spec-level document in one place instead of splitting them between the root and
`docs/`.

## Linking a choice to an ADR, or to a ticket when no ADR exists

**Decision.** Every row in the guide's choices table links to the ADR that holds the
reason and the rejected options where one exists. The Windows licence is the one choice
with no ADR of its own (it was decided in [ticket #5](https://github.com/phassle/clicktest-framework/issues/5),
before Spec #40, and only ever written up in `docs/research/windows-licence.md` on branch
`research/windows-licence` and `infra/azure/HUMAN-CHECKLIST.md`); that row links to the
ticket and the research note instead, matching how the Spec's own "Implementation
Decisions" section already links some decisions to ADRs and others straight to tickets.

**Why.** Writing a new ADR 0012 section to restate ticket #5's reasons would duplicate a
record that already exists and is already linked from `infra/azure/README.md` and the
human checklist; a reader who wants the full reasoning already has a direct path to it.

**Considered options**

- **Write a new ADR for the Windows licence choice, retroactively.** Rejected: nothing
  about this ticket's own build changed that decision or added a new reason or rejected
  option to it; an ADR "with the reason and rejected options" that just restates the
  research note would be a copy, not a new record.

## The five pieces of unfinished business

**Decision**, each per the user's own instruction for this ticket:

- **The mock fixture, not beefcake's real seed** ([ADR 0005](0005-front-desk-data-source-and-ui-framework.md)):
  a new follow-up issue, [#62](https://github.com/phassle/clicktest-framework/issues/62), rather
  than folded into an existing one — no existing issue named this, and it is a concrete,
  scoped piece of work (swap one file, confirm the existing Click tests still pass), not a
  parked question like #15–#18.
- **No video**: not a new issue. [#16](https://github.com/phassle/clicktest-framework/issues/16)
  ("Recorder and review for click tests, like Xcode") already names exactly this, and
  `docs/known-limitations.md` already pointed to it before this ticket. Commented instead,
  to make the link to Spec #40's wrap-up explicit without creating a duplicate.
- **The live `clicktest restore` proof** ([ticket #44](https://github.com/phassle/clicktest-framework/issues/44)):
  left open, not marked done anywhere in this ticket's own changes. The ADR
  (`0003-run-over-ssh.md`) and `infra/azure/HUMAN-CHECKLIST-44.md` already carry the exact
  steps and the "pending live proof" table; this ticket adds no claim that it ran.
- **Ticket #42's three open checks**: left open, called out by name in the guide's known
  limitations section and in `docs/known-limitations.md` (new bullet), rather than implied
  to be done by the README's existing "three checks remain" line alone.
- **The next real app**: named in the guide's follow-up section as context
  for #15 and #18's comments, with an explicit statement that its repository was not
  available to read and that no claim is made about its technology or architecture. This
  keeps #15/#18's comments honest about what is actually known versus assumed.

**Why.** Each of these was already decided by the user before this ticket started
(recorded in this ticket's own brief); this ADR's job is only to record *where* each
decision landed in the repo, so a later reader does not have to reconstruct why a new
issue exists for one gap and not another.

**Considered options**

- **Fold the real-seed follow-up into #18** (the survey of companies' real apps), since
  both are about "the demo's data isn't the real thing." Rejected: #18 is about *other*
  companies' apps and their own UIA exposure, a different question from beefcake's own
  seed data for *this* app; conflating them would make neither issue answerable by a
  single, scoped piece of work.
- **Close #15, #17 or #18 outright**, reasoning that each is now moot since the demo is
  finished. Rejected: ticket #53's own acceptance criterion says the four parked issues
  are "updated or closed," leaving the choice open per issue; none of the three carries a
  reason strong enough to close rather than leave for whoever adopts this next (the next real app's
  own needs, once its repository can actually be read, are what would settle Aspire and the
  UIA survey; the queue-versus-parallel-machines question in #17 depends on a scale this
  demo never reached). Commenting and leaving each open, per the rule for an unresolved
  choice, keeps the record honest rather than closing something a future adopter would
  only have to reopen.

## Consequences

`docs/adoption-guide.md` is the one file a team adopting this approach reads end to end;
`docs/known-limitations.md` stays the single running list it already was, with one new
bullet for ticket #42's open checks. Issues #15–#18 and #44 remain open, each now carrying
a comment or (for #44) an unchanged pending record that is honest about what is settled
and what is not. #62 and #63 are new, scoped follow-ups a future ticket can pick up
without re-deriving context from this ADR or `docs/known-limitations.md`.
