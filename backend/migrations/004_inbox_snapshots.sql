CREATE TABLE sf.inbox_snapshots (
  id uuid PRIMARY KEY,
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  actor_id uuid NOT NULL,
  expires_at timestamptz NOT NULL
);
CREATE INDEX inbox_snapshot_expiry ON sf.inbox_snapshots (expires_at);

CREATE TABLE sf.inbox_snapshot_cases (
  snapshot_id uuid NOT NULL REFERENCES sf.inbox_snapshots ON DELETE CASCADE,
  position integer NOT NULL CHECK (position > 0),
  case_id uuid NOT NULL,
  PRIMARY KEY (snapshot_id, position)
);

GRANT SELECT, INSERT, DELETE ON sf.inbox_snapshots TO supportflow_api;
-- PostgreSQL requires UPDATE on a column to take a row lock for SKIP LOCKED cleanup.
GRANT UPDATE (expires_at) ON sf.inbox_snapshots TO supportflow_api;
GRANT SELECT, INSERT ON sf.inbox_snapshot_cases TO supportflow_api;
