ALTER TABLE sf.case_messages
  ADD COLUMN corrects_message_id uuid,
  ADD CONSTRAINT case_message_scope_visibility UNIQUE (business_id, site_id, case_id, id, visibility),
  ADD CONSTRAINT case_message_correction_target
    FOREIGN KEY (business_id, site_id, case_id, corrects_message_id, visibility)
    REFERENCES sf.case_messages (business_id, site_id, case_id, id, visibility),
  ADD CONSTRAINT case_message_correction_other_entry CHECK (corrects_message_id IS DISTINCT FROM id);

CREATE INDEX case_message_correction_lookup
  ON sf.case_messages (business_id, site_id, case_id, corrects_message_id, visibility)
  WHERE corrects_message_id IS NOT NULL;

CREATE OR REPLACE VIEW sf.case_public_thread WITH (security_barrier = true) AS
  SELECT business_id, site_id, case_id, id, public_sequence, plain_text, committed_at, corrects_message_id
  FROM sf.case_messages WHERE public_sequence IS NOT NULL;
