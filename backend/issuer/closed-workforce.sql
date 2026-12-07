-- Review and apply only in the dedicated Supabase Auth issuer, before enabling providers.
-- SupportFlow's case database never runs this migration.
BEGIN;
CREATE SCHEMA supportflow_workforce;
REVOKE ALL ON SCHEMA supportflow_workforce FROM PUBLIC;

CREATE TABLE supportflow_workforce.approved_identities (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  provider text NOT NULL CHECK (provider IN ('google', 'azure', 'apple', 'facebook')),
  provider_id text NOT NULL CHECK (char_length(provider_id) BETWEEN 1 AND 512),
  PRIMARY KEY (provider, provider_id),
  UNIQUE (user_id, provider)
);
REVOKE ALL ON supportflow_workforce.approved_identities FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA supportflow_workforce TO supabase_auth_admin;
GRANT SELECT ON supportflow_workforce.approved_identities TO supabase_auth_admin;

CREATE FUNCTION supportflow_workforce.require_approved_identity() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  -- The operator can create an issuer user through the admin API's email enrollment path.
  IF NEW.provider = 'email' THEN RETURN NEW; END IF;
  IF NOT EXISTS (SELECT 1 FROM supportflow_workforce.approved_identities AS approved
    WHERE (approved.user_id, approved.provider, approved.provider_id) =
      (NEW.user_id, NEW.provider, NEW.provider_id)) THEN
    RAISE EXCEPTION 'Workforce identity is not enrolled' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION supportflow_workforce.require_approved_identity() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION supportflow_workforce.require_approved_identity() TO supabase_auth_admin;

CREATE TRIGGER supportflow_approved_identity
BEFORE INSERT OR UPDATE ON auth.identities
FOR EACH ROW EXECUTE FUNCTION supportflow_workforce.require_approved_identity();
COMMIT;
