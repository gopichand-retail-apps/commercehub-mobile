-- Existing snapshots remain valid until their original expiry.
ALTER TABLE sf.inbox_snapshots
  ADD COLUMN reuse_key text,
  ADD COLUMN membership_digest bytea;

CREATE INDEX inbox_snapshot_reuse ON sf.inbox_snapshots
  (reuse_key, membership_digest, expires_at DESC)
  WHERE reuse_key IS NOT NULL;
