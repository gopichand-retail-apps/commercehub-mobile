ALTER TABLE sf.accounts DROP CONSTRAINT accounts_role_check,
  ADD CONSTRAINT accounts_role_check CHECK (role IN ('owner', 'agent', 'supervisor'));

ALTER TABLE sf.cases DROP CONSTRAINT cases_status_check,
  DROP CONSTRAINT cases_revision_check,
  ADD CONSTRAINT cases_status_check CHECK (status IN ('open', 'assigned', 'inProgress', 'resolved')),
  ADD CONSTRAINT cases_revision_check CHECK (revision >= 1),
  ADD COLUMN assignee_id uuid,
  ADD COLUMN message_sequence integer NOT NULL DEFAULT 0,
  ADD COLUMN public_sequence integer NOT NULL DEFAULT 0,
  ADD CONSTRAINT case_assignee
    FOREIGN KEY (business_id, site_id, assignee_id) REFERENCES sf.accounts (business_id, site_id, id),
  ADD CONSTRAINT case_assignment_status CHECK ((status = 'open') = (assignee_id IS NULL)),
  ADD CONSTRAINT case_message_positions CHECK (message_sequence >= public_sequence AND public_sequence >= 0);

CREATE INDEX case_inbox_status ON sf.cases (business_id, site_id, status, updated_at DESC, id DESC);
CREATE INDEX case_assignee_lookup ON sf.cases (business_id, site_id, assignee_id);

ALTER TABLE sf.case_events DROP CONSTRAINT case_events_kind_check,
  ADD CONSTRAINT case_events_kind_check
    CHECK (kind IN ('created', 'claimed', 'assigned', 'started', 'resolved', 'reopened', 'prioritized', 'messageAdded')),
  ADD COLUMN details jsonb;

CREATE TABLE sf.case_work_receipts (
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  case_id uuid NOT NULL,
  actor_id uuid NOT NULL,
  operation_id uuid NOT NULL,
  fingerprint text NOT NULL,
  response jsonb NOT NULL,
  PRIMARY KEY (business_id, site_id, case_id, actor_id, operation_id),
  FOREIGN KEY (business_id, site_id, case_id) REFERENCES sf.cases (business_id, site_id, id),
  FOREIGN KEY (business_id, site_id, actor_id) REFERENCES sf.accounts (business_id, site_id, id)
);
CREATE INDEX case_work_receipt_actor ON sf.case_work_receipts (business_id, site_id, actor_id);

CREATE TABLE sf.case_messages (
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  case_id uuid NOT NULL,
  sequence integer NOT NULL CHECK (sequence > 0),
  public_sequence integer CHECK (public_sequence > 0),
  id uuid NOT NULL UNIQUE,
  sender_id uuid NOT NULL,
  visibility text NOT NULL CHECK (visibility IN ('internal', 'public')),
  plain_text text NOT NULL CHECK (char_length(plain_text) BETWEEN 1 AND 800),
  committed_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (business_id, site_id, case_id, sequence),
  FOREIGN KEY (business_id, site_id, case_id) REFERENCES sf.cases (business_id, site_id, id),
  FOREIGN KEY (business_id, site_id, sender_id) REFERENCES sf.accounts (business_id, site_id, id),
  CHECK ((visibility = 'public') = (public_sequence IS NOT NULL))
);
CREATE UNIQUE INDEX case_messages_public ON sf.case_messages (business_id, site_id, case_id, public_sequence)
  WHERE public_sequence IS NOT NULL;
CREATE INDEX case_messages_sender ON sf.case_messages (business_id, site_id, sender_id);

-- A future customer adapter must establish case ownership before reading this view.
CREATE VIEW sf.case_public_thread WITH (security_barrier = true) AS
  SELECT business_id, site_id, case_id, id, public_sequence, plain_text, committed_at
  FROM sf.case_messages WHERE public_sequence IS NOT NULL;

GRANT UPDATE (status, priority, assignee_id, updated_at, revision, message_sequence, public_sequence)
  ON sf.cases TO supportflow_api;
GRANT SELECT, INSERT ON sf.case_work_receipts, sf.case_messages TO supportflow_api;
GRANT SELECT ON sf.case_public_thread TO supportflow_api;
