-- Fixture data for the front desk app. Fixture date: 2026-01-15 (Spec 40,
-- "The cast"). Deterministic: a fixed list of INSERTs, not a random
-- generator, so the same file is produced on every run of build.sh (Spec 40
-- acceptance criterion: "The same fixture gives the same data on every
-- run.").
--
-- Rows 1-5 are the fixed cast the Spec's Scenarios name. Rows 6-9 are extra
-- members added only so search has more than the cast to filter (AC1: "the
-- matches are listed sorted by name"; "Lina Lind" and "Nils Berggren" give a
-- second match for substrings the cast itself also matches, e.g. "lind" and
-- "berg", without changing any Scenario's expected result).
INSERT INTO members (id, tenant_id, name, status) VALUES
  (1, 'demo', 'Anna Lindqvist', 'active'),
  (2, 'demo', 'Erik Holm', 'active'),
  (3, 'demo', 'Sara Nyberg', 'active'),
  (4, 'demo', 'Johan Berg', 'active'),
  (5, 'demo', 'Maria Ek', 'blocked'),
  (6, 'demo', 'Lina Lind', 'active'),
  (7, 'demo', 'Nils Berggren', 'active'),
  (8, 'demo', 'Zara Ziegler', 'former'),
  (9, 'demo', 'Otto Visby', 'active');

-- AC2's table, for #49 to build on: Anna active, Erik active-but-frozen,
-- Sara being cancelled (ends after the fixture date), Johan has none, Maria
-- (blocked member) still has an active subscription of her own.
INSERT INTO subscriptions (id, tenant_id, member_id, status, start_date, end_date) VALUES
  (1, 'demo', 1, 'active', '2025-01-01', NULL),
  (2, 'demo', 2, 'active', '2025-01-01', NULL),
  (3, 'demo', 3, 'cancelling', '2024-01-01', '2026-01-31'),
  (4, 'demo', 5, 'active', '2025-01-01', NULL);

-- Erik's freeze covers the fixture date (2026-01-15).
INSERT INTO freezes (id, subscription_id, start_date, end_date) VALUES
  (1, 2, '2026-01-10', '2026-01-20');

-- No access_events seeded: check-in (AC3, ticket #52) writes this table at
-- runtime (every granted and denied check-in is recorded there), so the
-- fixture itself starts with none -- a Click test's own copy always begins
-- with no member already checked in today.
