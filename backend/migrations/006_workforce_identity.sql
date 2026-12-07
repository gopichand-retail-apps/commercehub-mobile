CREATE TABLE sf.workforce_identities (
  issuer text NOT NULL CHECK (char_length(issuer) BETWEEN 1 AND 300),
  subject uuid NOT NULL,
  account_id uuid NOT NULL REFERENCES sf.accounts,
  linked_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  unlinked_at timestamptz,
  PRIMARY KEY (issuer, subject),
  UNIQUE (issuer, account_id)
);
CREATE INDEX workforce_identity_account ON sf.workforce_identities (account_id);

CREATE TABLE sf.workforce_signouts (
  issuer text NOT NULL,
  session_id uuid NOT NULL,
  account_id uuid NOT NULL REFERENCES sf.accounts,
  revoked_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (issuer, session_id)
);
CREATE INDEX workforce_signout_account ON sf.workforce_signouts (account_id);

ALTER TABLE sf.access_events DROP CONSTRAINT access_events_operation_check;
ALTER TABLE sf.access_events ADD CHECK (
  operation IN ('bootstrap', 'enroll', 'revoke', 'recover', 'linkWorkforce', 'unlinkWorkforce')
);
GRANT SELECT ON sf.workforce_identities, sf.workforce_signouts TO supportflow_api;
GRANT INSERT ON sf.workforce_signouts TO supportflow_api;
GRANT SELECT (business_id) ON sf.installation TO supportflow_api;
