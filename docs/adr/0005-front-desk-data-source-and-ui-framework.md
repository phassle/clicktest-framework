# Front desk app: data source, UI framework, and a mock fixture

> **2026-12-07:** the example app is WinForms on .NET 10 now ([ADR 0016](0016-dotnet-10-and-sdks-from-the-projects.md)). .NET 8 left support on 2026-11-10.

**Context.** [Ticket 28](https://github.com/phassle/clicktest-framework/issues/28) asked how the front desk app gets its data and whether it is built with WinForms or WPF, for [ticket 46](https://github.com/phassle/clicktest-framework/issues/46) (search, AC1) to build on.

**Decision.** WinForms on .NET 8, the same framework the trivial app already proved the two loops with (ticket 41). The app reads beefcake's SQLite file directly, with plain SQL through `Microsoft.Data.Sqlite` (an ADO.NET driver, not an ORM) — no repository abstraction beyond `FrontDesk.Core.MemberRepository`, and no second data-access layer. All date logic goes through one `IClock` (`FixedClock`/`SystemClock`), which `--today` overrides.

**Why.** WinForms needs no separate UI stack to learn or demonstrate, and ticket 41 already measured it working on both the hosted Windows runner and (step 2 of the Spec's build order) the Azure Target. Plain SQL over an ORM keeps the data-access seam small and avoids tying the demo to an ORM's own migration/model story for three tables that are only ever read.

**Deviation: a mock fixture, not beefcake's real seed.** Ticket 46's own text says: "A seeded database is checked into this repo as a fixture, produced once with beefcake's seed at its smallest scale... If you do not have [read access to `Monterro-External/beefcake-platform`], stop and ask for the database file; do not invent a schema." The agent run that built this ticket had no such access. The user's decision (2026-12-02) was to proceed anyway: build a schema modelled on the existing research note (`docs/research/beefcake-platform.md`, beefcake commit `4e1c458a748ba1548488a76ebb6ace1ac068e41d`), covering only the tables the three front desk features need (members, subscriptions, freezes, access events), with the five-member cast from the Spec plus a few extra members so search has something to filter, fixture date 2026-01-15. A checked-in script (`fixtures/front-desk/build.sh`) builds the database deterministically; the result (`fixtures/front-desk/front-desk.db`) is checked in. See `fixtures/front-desk/NOTE.md` for the full record and `docs/known-limitations.md` for this entry.

**Considered options**

- **A small API added to beefcake**, so the app would call HTTP instead of reading SQLite directly. Rejected: beefcake's own research note found no existing route that returns per-member data, so this would mean building and maintaining a new API surface in a repo this demo does not touch, for a read-only desktop app that can open the same file directly.
- **A mock of our own, invented independently of beefcake's schema.** This is effectively what was built, but the schema is not invented from nothing: it is modelled on the research note's direct read of beefcake's `schema.ts`, so swapping in the real seed (follow-up [ticket 53](https://github.com/phassle/clicktest-framework/issues/53)) should need no change to `FrontDesk.Core.MemberRepository`'s SQL, only to the fixture file it points at.
- **WPF.** Rejected along with the trivial app's own choice (ticket 41): no reason surfaced to depart from WinForms once it was already measured working.

**Consequences.** `FrontDesk.Core.MemberRepository` is written against the mock schema's exact column names (`members.id/tenant_id/name/status`), which match beefcake's own naming per the research note, so the swap in ticket 53 is expected to be a fixture-file change, not a query rewrite — but this is unverified against the real seed, since this ticket had no access to produce one.
