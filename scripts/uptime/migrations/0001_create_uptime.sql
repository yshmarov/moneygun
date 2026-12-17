-- The uptime monitor's whole schema. Apply it with `npm run migrate`.
--
-- Times are UTC strings to the minute, like 2026-12-07T10:01, so they sort and
-- compare as text. `surface` is a probe's key in wrangler.jsonc (by default the
-- slug of its name); it is plain text on purpose, so probes can be added without
-- a migration. Renaming a probe without setting its `key` starts a new history.
-- 'health' is reserved for the application's own health checks.

-- One row per scheduled minute and probed page: the uptime figure is computed
-- from this table alone. The primary key drops a cron trigger that fires twice.
-- `excluded` is decided once, when the minute is recorded, so the status page
-- and the monthly report leave out the same minutes even if an announcement is
-- cancelled later.
CREATE TABLE availability (
  minute TEXT NOT NULL,
  surface TEXT NOT NULL,
  ok INTEGER NOT NULL CHECK (ok IN (0, 1)),
  status INTEGER,
  duration_ms INTEGER NOT NULL,
  excluded INTEGER NOT NULL DEFAULT 0 CHECK (excluded IN (0, 1)),
  PRIMARY KEY (minute, surface)
) WITHOUT ROWID;

-- The application's own verdict from /health, every five minutes, with the names
-- of the failing checks only. Never part of the uptime figure: a stale cache or
-- a missed backup is not downtime.
CREATE TABLE health (
  minute TEXT NOT NULL PRIMARY KEY,
  ok INTEGER NOT NULL CHECK (ok IN (0, 1)),
  status INTEGER,
  failing TEXT
) WITHOUT ROWID;

-- Two failures in a row open an incident; the next success closes it.
-- `alerted` stays 0 until an alert was actually delivered, so an alert that
-- failed to send is tried again on the next minute.
CREATE TABLE incidents (
  id INTEGER PRIMARY KEY,
  target TEXT NOT NULL,
  started_at TEXT NOT NULL,
  ended_at TEXT,
  detail TEXT,
  alerted INTEGER NOT NULL DEFAULT 0
);

CREATE UNIQUE INDEX incidents_one_open_per_target ON incidents (target) WHERE ended_at IS NULL;

-- Measured and up minutes per UTC day and surface, so the status page reads one
-- row per day instead of 1,440. A trigger counts each minute in the same
-- statement that records it, so the page cannot drift from the report if D1
-- fails between two writes. An insert skipped by ON CONFLICT DO NOTHING fires no
-- trigger, and excluded (maintenance) minutes are not counted.
CREATE TABLE daily (
  day TEXT NOT NULL,
  surface TEXT NOT NULL,
  measured INTEGER NOT NULL,
  up INTEGER NOT NULL,
  PRIMARY KEY (day, surface)
) WITHOUT ROWID;

CREATE TRIGGER availability_counts_daily AFTER INSERT ON availability WHEN NEW.excluded = 0
BEGIN
  INSERT INTO daily (day, surface, measured, up) VALUES (substr(NEW.minute, 1, 10), NEW.surface, 1, NEW.ok)
  ON CONFLICT (day, surface) DO UPDATE SET measured = measured + 1, up = up + excluded.up;
END;

-- Answered checks per ten minutes, for the status page's chart: 144 rows a day
-- and surface to read, not 1,440. Failed checks are downtime, not slow answers.
CREATE TABLE response_times (
  slot TEXT NOT NULL,
  surface TEXT NOT NULL,
  checks INTEGER NOT NULL,
  total_ms INTEGER NOT NULL,
  PRIMARY KEY (slot, surface)
) WITHOUT ROWID;

CREATE TRIGGER availability_counts_response_times AFTER INSERT ON availability WHEN NEW.ok = 1
BEGIN
  INSERT INTO response_times (slot, surface, checks, total_ms) VALUES (substr(NEW.minute, 1, 15) || '0', NEW.surface, 1, NEW.duration_ms)
  ON CONFLICT (slot, surface) DO UPDATE SET checks = checks + 1, total_ms = total_ms + excluded.total_ms;
END;

-- Planned maintenance, announced on the status page. It is left out of the
-- uptime figure only when it was announced early enough (see
-- MAINTENANCE_NOTICE_HOURS), so the announcement time comes from the database
-- and a new time means a new announcement, never an edit.
CREATE TABLE maintenance (
  id INTEGER PRIMARY KEY,
  announced_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M', 'now')),
  starts_at TEXT NOT NULL,
  ends_at TEXT NOT NULL CHECK (ends_at > starts_at),
  summary TEXT NOT NULL
);
