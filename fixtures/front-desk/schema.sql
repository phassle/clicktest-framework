-- Schema for the front desk app's fixture database.
--
-- Modelled on beefcake-platform's own schema (read at commit
-- 4e1c458a748ba1548488a76ebb6ace1ac068e41d on its default branch `develop`;
-- see docs/research/beefcake-platform.md on branch research/beefcake-platform
-- and fixtures/front-desk/NOTE.md beside this file), cut down to only the
-- tables the three front desk features need: members, subscriptions,
-- freezes and access events. Column names and allowed values follow that
-- research note's read of src/db/schema.ts.
PRAGMA foreign_keys = ON;

CREATE TABLE members (
  id INTEGER PRIMARY KEY,
  tenant_id TEXT NOT NULL,
  name TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('active', 'blocked', 'former'))
);

CREATE TABLE subscriptions (
  id INTEGER PRIMARY KEY,
  tenant_id TEXT NOT NULL,
  member_id INTEGER NOT NULL REFERENCES members (id),
  status TEXT NOT NULL CHECK (status IN ('pending', 'active', 'cancelling', 'cancelled')),
  start_date TEXT NOT NULL,
  end_date TEXT
);

CREATE TABLE freezes (
  id INTEGER PRIMARY KEY,
  subscription_id INTEGER NOT NULL REFERENCES subscriptions (id),
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL
);

CREATE TABLE access_events (
  id INTEGER PRIMARY KEY,
  tenant_id TEXT NOT NULL,
  member_id INTEGER NOT NULL REFERENCES members (id),
  at TEXT NOT NULL,
  day TEXT NOT NULL,
  result TEXT NOT NULL CHECK (result IN ('granted', 'denied')),
  reason TEXT,
  source TEXT NOT NULL DEFAULT 'front_desk'
);
