-- NODALTRA Accounting OS — Syncfy provider-native integration
-- Stores only provider IDs and masked metadata; never stores bank credentials or Syncfy session tokens.
BEGIN;

ALTER TABLE treasury.bank_data_connections
  ADD COLUMN provider_user_ref text,
  ADD CONSTRAINT ck_bank_feed_syncfy_user_reference CHECK (
    provider_code <> 'syncfy' OR
    (provider_user_ref IS NOT NULL AND length(btrim(provider_user_ref)) BETWEEN 1 AND 180)
  );

CREATE TABLE IF NOT EXISTS treasury.bank_feed_provider_users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  legal_entity_id uuid NOT NULL,
  provider_code text NOT NULL CHECK (provider_code='syncfy'),
  provider_user_ref text NOT NULL CHECK (length(btrim(provider_user_ref)) BETWEEN 1 AND 180),
  external_reference text NOT NULL CHECK (length(btrim(external_reference)) BETWEEN 1 AND 180),
  connection_status text NOT NULL DEFAULT 'active'
    CHECK (connection_status IN ('active','paused','revoked')),
  created_by uuid NOT NULL REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_bank_feed_provider_users_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_feed_provider_user_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT uq_bank_feed_provider_user_entity UNIQUE (provider_code,organization_id,legal_entity_id),
  CONSTRAINT uq_bank_feed_provider_user_ref UNIQUE (provider_code,provider_user_ref)
);

CREATE TABLE IF NOT EXISTS treasury.bank_feed_provider_credentials (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  provider_user_id uuid NOT NULL,
  provider_credential_ref text NOT NULL CHECK (length(btrim(provider_credential_ref)) BETWEEN 1 AND 180),
  site_name text,
  institution_name text,
  credential_status text NOT NULL DEFAULT 'pending'
    CHECK (credential_status IN ('pending','authorized','reauthentication_required','disabled','error')),
  is_two_factor_required boolean NOT NULL DEFAULT false,
  last_provider_refresh_at timestamptz,
  last_discovered_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_bank_feed_provider_credentials_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_feed_provider_credential_user
    FOREIGN KEY (organization_id,provider_user_id)
    REFERENCES treasury.bank_feed_provider_users(organization_id,id),
  CONSTRAINT uq_bank_feed_provider_credential_ref
    UNIQUE (organization_id,provider_user_id,provider_credential_ref)
);

CREATE TABLE IF NOT EXISTS treasury.bank_feed_provider_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  legal_entity_id uuid NOT NULL,
  provider_user_id uuid NOT NULL,
  provider_credential_id uuid NOT NULL,
  provider_account_ref text NOT NULL CHECK (length(btrim(provider_account_ref)) BETWEEN 1 AND 180),
  bank_name text,
  account_name text NOT NULL,
  account_reference_masked text,
  currency_code char(3) CHECK (currency_code IS NULL OR currency_code ~ '^[A-Z]{3}$'),
  mapping_status text NOT NULL DEFAULT 'pending_mapping'
    CHECK (mapping_status IN ('pending_mapping','mapped','disabled')),
  mapped_bank_account_id uuid,
  first_seen_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_bank_feed_provider_accounts_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_feed_provider_account_user
    FOREIGN KEY (organization_id,provider_user_id)
    REFERENCES treasury.bank_feed_provider_users(organization_id,id),
  CONSTRAINT fk_bank_feed_provider_account_credential
    FOREIGN KEY (organization_id,provider_credential_id)
    REFERENCES treasury.bank_feed_provider_credentials(organization_id,id),
  CONSTRAINT fk_bank_feed_provider_account_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT fk_bank_feed_provider_account_local
    FOREIGN KEY (organization_id,mapped_bank_account_id)
    REFERENCES treasury.bank_accounts(organization_id,id),
  CONSTRAINT uq_bank_feed_provider_account_ref
    UNIQUE (organization_id,provider_credential_id,provider_account_ref),
  CONSTRAINT ck_bank_feed_provider_account_mapping CHECK (
    (mapping_status='mapped' AND mapped_bank_account_id IS NOT NULL)
    OR (mapping_status<>'mapped' AND mapped_bank_account_id IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS ix_bank_feed_provider_accounts_mapping
  ON treasury.bank_feed_provider_accounts(organization_id,legal_entity_id,mapping_status);

CREATE TABLE IF NOT EXISTS treasury.syncfy_webhook_inbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  legal_entity_id uuid NOT NULL,
  provider_code text NOT NULL DEFAULT 'syncfy' CHECK (provider_code='syncfy'),
  provider_user_ref text NOT NULL,
  provider_credential_ref text,
  provider_event_id text NOT NULL,
  event_type text NOT NULL CHECK (event_type IN ('credential_create','credential_update','refresh')),
  is_executing boolean NOT NULL DEFAULT false,
  payload_sha256 char(64) NOT NULL CHECK (payload_sha256 ~ '^[a-f0-9]{64}$'),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','processing','processed','failed','dead_letter')),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  next_attempt_at timestamptz NOT NULL DEFAULT now(),
  last_error_code text,
  received_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  CONSTRAINT uq_syncfy_webhook_inbox_event UNIQUE (provider_event_id),
  CONSTRAINT uq_syncfy_webhook_inbox_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_syncfy_webhook_inbox_provider_user
    FOREIGN KEY (provider_code, organization_id, legal_entity_id)
    REFERENCES treasury.bank_feed_provider_users(provider_code,organization_id,legal_entity_id)
    DEFERRABLE INITIALLY IMMEDIATE
);

CREATE INDEX IF NOT EXISTS ix_syncfy_webhook_inbox_claim
  ON treasury.syncfy_webhook_inbox(status,next_attempt_at,received_at)
  WHERE status IN ('pending','failed');

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'bank_feed_provider_users',
    'bank_feed_provider_credentials',
    'bank_feed_provider_accounts',
    'syncfy_webhook_inbox'
  ] LOOP
    EXECUTE format('ALTER TABLE treasury.%I ENABLE ROW LEVEL SECURITY',t);
    EXECUTE format('ALTER TABLE treasury.%I FORCE ROW LEVEL SECURITY',t);
  END LOOP;
END $$;

CREATE POLICY bank_feed_provider_users_tenant
  ON treasury.bank_feed_provider_users
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());
CREATE POLICY bank_feed_provider_credentials_tenant
  ON treasury.bank_feed_provider_credentials
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());
CREATE POLICY bank_feed_provider_accounts_tenant
  ON treasury.bank_feed_provider_accounts
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());
CREATE POLICY syncfy_webhook_inbox_tenant
  ON treasury.syncfy_webhook_inbox
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

GRANT SELECT,INSERT,UPDATE ON treasury.bank_feed_provider_users TO nodaltra_api_runtime;
GRANT SELECT,INSERT,UPDATE ON treasury.bank_feed_provider_credentials TO nodaltra_api_runtime;
GRANT SELECT,INSERT,UPDATE ON treasury.bank_feed_provider_accounts TO nodaltra_api_runtime;

-- Resolve a native Syncfy webhook to a tenant and enqueue it without allowing the caller to submit an org id.
CREATE OR REPLACE FUNCTION treasury.mark_syncfy_account_synced(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_account_ref text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  UPDATE treasury.bank_data_connections
     SET connection_status='active',last_event_at=now(),last_successful_sync_at=now(),
         failure_count=0,updated_at=now()
   WHERE provider_code='syncfy'
     AND provider_user_ref=p_provider_user_ref
     AND provider_connection_ref=p_provider_credential_ref
     AND provider_account_ref=p_provider_account_ref
     AND connection_status IN ('awaiting_first_sync','active');
END;
$$;

REVOKE ALL ON FUNCTION treasury.enqueue_syncfy_webhook(text,text,text,text,boolean,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.claim_syncfy_webhook_events(integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.finish_syncfy_webhook_event(uuid,boolean,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.upsert_syncfy_credential_snapshot(text,text,text,text,text,boolean,timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.upsert_syncfy_provider_accounts(text,text,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.list_syncfy_mapped_accounts(text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.ingest_syncfy_bank_feed_event(text,text,text,text,text,date,date,text,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.mark_syncfy_account_synced(text,text,text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION treasury.enqueue_syncfy_webhook(text,text,text,text,boolean,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.claim_syncfy_webhook_events(integer) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.finish_syncfy_webhook_event(uuid,boolean,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.upsert_syncfy_credential_snapshot(text,text,text,text,text,boolean,timestamptz) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.upsert_syncfy_provider_accounts(text,text,jsonb) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.list_syncfy_mapped_accounts(text,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.ingest_syncfy_bank_feed_event(text,text,text,text,text,date,date,text,jsonb) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.mark_syncfy_account_synced(text,text,text) TO nodaltra_api_runtime;

COMMIT;
