CREATE SCHEMA sf;
REVOKE ALL ON SCHEMA sf FROM PUBLIC;
GRANT USAGE ON SCHEMA sf TO supportflow_api;

CREATE TABLE sf.businesses (
  id uuid PRIMARY KEY,
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80)
);
CREATE TABLE sf.sites (
  business_id uuid NOT NULL REFERENCES sf.businesses,
  id uuid NOT NULL,
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
  PRIMARY KEY (business_id, id)
);
CREATE TABLE sf.accounts (
  id uuid PRIMARY KEY,
  username text UNIQUE NOT NULL CHECK (username ~ '^[a-z0-9][a-z0-9._-]{2,39}$'),
  password_hash text NOT NULL,
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  role text NOT NULL CHECK (role IN ('owner', 'agent')),
  enabled boolean NOT NULL DEFAULT true,
  FOREIGN KEY (business_id, site_id) REFERENCES sf.sites,
  UNIQUE (business_id, site_id, id)
);
CREATE UNIQUE INDEX one_owner_per_business ON sf.accounts (business_id) WHERE role = 'owner';

CREATE TABLE sf.installation (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  business_id uuid NOT NULL REFERENCES sf.businesses
);
CREATE INDEX installation_business ON sf.installation (business_id);

CREATE TABLE sf.sessions (
  token_hash text PRIMARY KEY CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  account_id uuid NOT NULL REFERENCES sf.accounts,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  CHECK (expires_at > created_at)
);
CREATE INDEX sessions_account ON sf.sessions (account_id, expires_at DESC);
CREATE INDEX sessions_expiry ON sf.sessions (expires_at);

CREATE TABLE sf.cases (
  id uuid PRIMARY KEY,
  intake_number bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  creator_id uuid NOT NULL,
  subject text NOT NULL CHECK (char_length(subject) BETWEEN 5 AND 120),
  category text NOT NULL CHECK (category IN ('order', 'product', 'account', 'other')),
  priority text NOT NULL CHECK (priority IN ('low', 'normal', 'high', 'urgent')),
  status text NOT NULL DEFAULT 'open' CHECK (status = 'open'),
  source text NOT NULL DEFAULT 'manual' CHECK (source = 'manual'),
  order_reference text CHECK (char_length(order_reference) BETWEEN 1 AND 64),
  revision integer NOT NULL DEFAULT 1 CHECK (revision = 1),
  updated_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (business_id, site_id, creator_id) REFERENCES sf.accounts (business_id, site_id, id),
  UNIQUE (business_id, site_id, id)
);
CREATE INDEX case_inbox ON sf.cases (business_id, site_id, updated_at DESC, id DESC);
CREATE INDEX cases_creator ON sf.cases (business_id, site_id, creator_id);

CREATE TABLE sf.case_events (
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  case_id uuid NOT NULL,
  revision integer NOT NULL,
  actor_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind = 'created'),
  recorded_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (business_id, site_id, case_id, revision),
  FOREIGN KEY (business_id, site_id, case_id) REFERENCES sf.cases (business_id, site_id, id),
  FOREIGN KEY (business_id, site_id, actor_id) REFERENCES sf.accounts (business_id, site_id, id)
);
CREATE INDEX case_event_actor ON sf.case_events (business_id, site_id, actor_id);

CREATE TABLE sf.case_receipts (
  business_id uuid NOT NULL,
  site_id uuid NOT NULL,
  actor_id uuid NOT NULL,
  operation_id uuid NOT NULL,
  case_id uuid NOT NULL,
  fingerprint text NOT NULL,
  response jsonb NOT NULL,
  PRIMARY KEY (business_id, site_id, actor_id, operation_id),
  FOREIGN KEY (business_id, site_id, actor_id) REFERENCES sf.accounts (business_id, site_id, id),
  FOREIGN KEY (business_id, site_id, case_id) REFERENCES sf.cases (business_id, site_id, id)
);
CREATE INDEX case_receipt_case ON sf.case_receipts (business_id, site_id, case_id);

CREATE TABLE sf.access_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_id uuid NOT NULL REFERENCES sf.accounts,
  target_id uuid NOT NULL REFERENCES sf.accounts,
  operation text NOT NULL CHECK (operation IN ('bootstrap', 'enroll', 'revoke', 'recover')),
  recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX access_event_actor ON sf.access_events (actor_id);
CREATE INDEX access_event_target ON sf.access_events (target_id);

GRANT SELECT ON sf.businesses, sf.sites, sf.accounts TO supportflow_api;
GRANT SELECT, INSERT ON sf.sessions TO supportflow_api;
GRANT UPDATE (revoked_at) ON sf.sessions TO supportflow_api;
GRANT SELECT, INSERT ON sf.cases, sf.case_events, sf.case_receipts TO supportflow_api;
GRANT USAGE ON SEQUENCE sf.cases_intake_number_seq TO supportflow_api;
