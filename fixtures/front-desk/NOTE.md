# The front desk fixture database

**This is a mock, not beefcake's seed.** Ticket #46 ("Front desk app: search
for a member") says: "A seeded database is checked into this repo as a
fixture, produced once with beefcake's seed at its smallest scale... If you
do not have [read access to `Monterro-External/beefcake-platform`], stop and
ask for the database file; do not invent a schema." This agent run has no
such access, and the user's decision (2026-12-02) was to proceed with a mock
rather than stop: build a schema modelled on the existing research note
(`docs/research/beefcake-platform.md`, branch `research/beefcake-platform`,
read at beefcake commit `4e1c458a748ba1548488a76ebb6ace1ac068e41d`), covering
only the tables the three front desk features need, with the five-member
cast from the Spec plus a few extra members so search has something to
filter. This deviation is also recorded in
[ADR 0005](../../docs/adr/0005-front-desk-data-source-and-ui-framework.md)
and `docs/known-limitations.md`.

**Follow-up.** Swapping this mock for a database actually produced by
beefcake's seed (`npm run db:reset -- --today 2026-01-15`, per that research
note) is tracked as follow-up work for
[ticket #53](https://github.com/phassle/App-QA-POC/issues/53), once someone
running this agent has read access to `Monterro-External/beefcake-platform`.

## Schema

`schema.sql`: four tables, cut down from beefcake's own `schema.ts` to only
what search (AC1, this ticket), subscription status (AC2, #49) and check-in
(AC3, #52) need: `members` (id, tenant_id, name, status), `subscriptions`
(id, tenant_id, member_id, status, start_date, end_date), `freezes` (id,
subscription_id, start_date, end_date), `access_events` (id, tenant_id,
member_id, at, day, result, reason, source). Column names and the allowed
values for `status`/`result` match beefcake's own (`active`/`blocked`/
`former` for members, `pending`/`active`/`cancelling`/`cancelled` for
subscriptions, `granted`/`denied` for access events, `source` defaulting to
`'front_desk'`).

## Seed command

There is no beefcake seed command here: `seed.sql` is a fixed list of
`INSERT` statements, run by `build.sh` (`bash fixtures/front-desk/build.sh`,
needs the `sqlite3` CLI). Being a fixed list rather than a random generator
is what makes it deterministic (Spec 40 acceptance criterion: "The same
fixture gives the same data on every run"): running `build.sh` twice
produces a byte-identical `front-desk.db`.

## The cast

Fixture date: **2026-01-15** (Spec 40, "The cast"). Rows 1-5 below are the
five members the Spec's Scenarios name by name; rows 6-9 are extra members
added only so AC1's search has more than the cast to filter (e.g. "lind" and
"berg" each match a second member, to exercise sorting by name without
changing any Scenario's expected result).

| Member | Member status | Subscription |
|---|---|---|
| Anna Lindqvist | Active | Active |
| Erik Holm | Active | Active, with a freeze that covers 2026-01-15 |
| Sara Nyberg | Active | Being cancelled, ends 2026-01-31 |
| Johan Berg | Active | None |
| Maria Ek | Blocked | Active |
| Lina Lind | Active | None (extra, for search) |
| Nils Berggren | Active | None (extra, for search) |
| Zara Ziegler | Former | None (extra, for search) |
| Otto Visby | Active | None (extra, for search) |

## Regenerating

```bash
bash fixtures/front-desk/build.sh
```

Commit the resulting `front-desk.db` alongside any change to `schema.sql` or
`seed.sql`.
