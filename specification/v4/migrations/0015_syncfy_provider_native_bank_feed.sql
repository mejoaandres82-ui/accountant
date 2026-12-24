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
  currency_code char(3) CHECK (currency_code IS NULL OR currency_code ~ '^[A-Z]{3}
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
CREATE OR REPLACE FUNCTION treasury.enqueue_syncfy_webhook(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_event_id text,
  p_event_type text,
  p_is_executing boolean,
  p_payload_sha256 text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_id uuid;
  v_inserted integer := 0;
BEGIN
  IF p_provider_user_ref IS NULL OR length(btrim(p_provider_user_ref)) NOT BETWEEN 1 AND 180
     OR p_provider_event_id IS NULL OR length(btrim(p_provider_event_id)) NOT BETWEEN 1 AND 180
     OR p_event_type NOT IN ('credential_create','credential_update','refresh')
     OR p_payload_sha256 !~ '^[a-f0-9]{64}$' THEN
    RAISE EXCEPTION 'Invalid Syncfy webhook envelope' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_user
    FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy'
     AND provider_user_ref=p_provider_user_ref
     AND connection_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown Syncfy provider user' USING ERRCODE='42501';
  END IF;

  INSERT INTO treasury.syncfy_webhook_inbox (
    organization_id,legal_entity_id,provider_user_ref,provider_credential_ref,
    provider_event_id,event_type,is_executing,payload_sha256
  ) VALUES (
    v_user.organization_id,v_user.legal_entity_id,p_provider_user_ref,
    NULLIF(p_provider_credential_ref,''),p_provider_event_id,p_event_type,p_is_executing,p_payload_sha256
  )
  ON CONFLICT (provider_event_id) DO NOTHING
  RETURNING id INTO v_id;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  RETURN jsonb_build_object(
    'accepted',true,
    'duplicate',(v_inserted=0),
    'queued',(v_inserted=1),
    'eventId',v_id
  );
END;
$$;

-- Claim work across tenants with SKIP LOCKED; no direct inbox table privileges are given to the Worker.
CREATE OR REPLACE FUNCTION treasury.claim_syncfy_webhook_events(p_limit integer DEFAULT 10)
RETURNS TABLE (
  id uuid,
  organization_id uuid,
  legal_entity_id uuid,
  provider_user_ref text,
  provider_credential_ref text,
  provider_event_id text,
  event_type text,
  is_executing boolean,
  attempt_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  RETURN QUERY
  WITH picked AS (
    SELECT e.id
      FROM treasury.syncfy_webhook_inbox e
     WHERE e.status IN ('pending','failed')
       AND e.next_attempt_at<=now()
       AND e.attempt_count<8
       AND e.provider_credential_ref IS NOT NULL
       AND e.is_executing=false
     ORDER BY e.received_at,e.id
     FOR UPDATE SKIP LOCKED
     LIMIT LEAST(GREATEST(COALESCE(p_limit,10),1),50)
  )
  UPDATE treasury.syncfy_webhook_inbox e
     SET status='processing',attempt_count=e.attempt_count+1,last_error_code=NULL
    FROM picked p
   WHERE e.id=p.id
  RETURNING e.id,e.organization_id,e.legal_entity_id,e.provider_user_ref,
            e.provider_credential_ref,e.provider_event_id,e.event_type,e.is_executing,e.attempt_count;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.finish_syncfy_webhook_event(
  p_event_id uuid,
  p_success boolean,
  p_error_code text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  UPDATE treasury.syncfy_webhook_inbox
     SET status=CASE WHEN p_success THEN 'processed'
                     WHEN attempt_count>=8 THEN 'dead_letter'
                     ELSE 'failed' END,
         next_attempt_at=CASE WHEN p_success THEN next_attempt_at
                              ELSE now() + make_interval(mins => LEAST(60, power(2, LEAST(attempt_count,5))::integer)) END,
         last_error_code=CASE WHEN p_success THEN NULL
                              ELSE left(COALESCE(p_error_code,'SYNC_FAILED'),80) END,
         processed_at=CASE WHEN p_success THEN now() ELSE NULL END
   WHERE id=p_event_id AND status='processing';
END;
$$;

CREATE OR REPLACE FUNCTION treasury.upsert_syncfy_credential_snapshot(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_site_name text,
  p_institution_name text,
  p_credential_status text,
  p_is_two_factor_required boolean,
  p_last_provider_refresh_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_id uuid;
BEGIN
  SELECT * INTO v_user FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy' AND provider_user_ref=p_provider_user_ref AND connection_status='active';
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown Syncfy user' USING ERRCODE='42501'; END IF;
  INSERT INTO treasury.bank_feed_provider_credentials (
    organization_id,provider_user_id,provider_credential_ref,site_name,institution_name,
    credential_status,is_two_factor_required,last_provider_refresh_at,last_discovered_at
  ) VALUES (
    v_user.organization_id,v_user.id,p_provider_credential_ref,left(p_site_name,180),left(p_institution_name,180),
    p_credential_status,p_is_two_factor_required,p_last_provider_refresh_at,now()
  )
  ON CONFLICT (organization_id,provider_user_id,provider_credential_ref) DO UPDATE
    SET site_name=EXCLUDED.site_name,
        institution_name=EXCLUDED.institution_name,
        credential_status=EXCLUDED.credential_status,
        is_two_factor_required=EXCLUDED.is_two_factor_required,
        last_provider_refresh_at=COALESCE(EXCLUDED.last_provider_refresh_at,treasury.bank_feed_provider_credentials.last_provider_refresh_at),
        last_discovered_at=now(),
        updated_at=now()
  RETURNING id INTO v_id;
  UPDATE treasury.bank_data_connections
     SET connection_status=CASE
       WHEN p_credential_status='reauthentication_required' THEN 'reauthorization_required'
       WHEN p_credential_status='authorized' AND connection_status='reauthorization_required' THEN 'awaiting_first_sync'
       ELSE connection_status
     END,
     updated_at=now()
   WHERE provider_code='syncfy'
     AND provider_user_ref=p_provider_user_ref
     AND provider_connection_ref=p_provider_credential_ref
     AND connection_status IN ('awaiting_first_sync','active','reauthorization_required');

  RETURN v_id;
END;
$;

CREATE OR REPLACE FUNCTION treasury.upsert_syncfy_provider_accounts(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_accounts jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_credential treasury.bank_feed_provider_credentials%ROWTYPE;
  v_count integer := 0;
BEGIN
  SELECT * INTO v_user FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy' AND provider_user_ref=p_provider_user_ref AND connection_status='active';
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown Syncfy user' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_credential FROM treasury.bank_feed_provider_credentials
   WHERE organization_id=v_user.organization_id AND provider_user_id=v_user.id
     AND provider_credential_ref=p_provider_credential_ref;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown Syncfy credential' USING ERRCODE='42501'; END IF;
  IF jsonb_typeof(p_accounts)<>'array' OR jsonb_array_length(p_accounts)>200 THEN
    RAISE EXCEPTION 'Invalid Syncfy accounts collection' USING ERRCODE='22023';
  END IF;

  INSERT INTO treasury.bank_feed_provider_accounts (
    organization_id,legal_entity_id,provider_user_id,provider_credential_id,provider_account_ref,
    bank_name,account_name,account_reference_masked,currency_code,available_balance,
    mapping_status,mapped_bank_account_id
  )
  SELECT v_user.organization_id,v_user.legal_entity_id,v_user.id,v_credential.id,
         x.provider_account_ref,left(x.bank_name,180),left(x.account_name,180),
         x.account_reference_masked,x.currency_code,x.available_balance,
         COALESCE(existing.mapping_status,'pending_mapping'),
         existing.mapped_bank_account_id
    FROM jsonb_to_recordset(p_accounts) AS x(
      provider_account_ref text,
      bank_name text,
      account_name text,
      account_reference_masked text,
      currency_code text,
      available_balance numeric
    )
    LEFT JOIN treasury.bank_feed_provider_accounts existing
      ON existing.organization_id=v_user.organization_id
     AND existing.provider_credential_id=v_credential.id
     AND existing.provider_account_ref=x.provider_account_ref
  ON CONFLICT (organization_id,provider_credential_id,provider_account_ref) DO UPDATE
    SET bank_name=EXCLUDED.bank_name,
        account_name=EXCLUDED.account_name,
        account_reference_masked=EXCLUDED.account_reference_masked,
        currency_code=EXCLUDED.currency_code,
        available_balance=EXCLUDED.available_balance,
        last_seen_at=now();
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.list_syncfy_mapped_accounts(
  p_provider_user_ref text,
  p_provider_credential_ref text
)
RETURNS TABLE (
  organization_id uuid,
  legal_entity_id uuid,
  bank_account_id uuid,
  provider_credential_ref text,
  provider_account_ref text,
  currency_code text,
  last_successful_sync_at timestamptz
)
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
  SELECT c.organization_id,c.legal_entity_id,c.bank_account_id,c.provider_connection_ref,
         c.provider_account_ref,b.currency_code::text,c.last_successful_sync_at
    FROM treasury.bank_data_connections c
    JOIN treasury.bank_accounts b
      ON b.organization_id=c.organization_id AND b.id=c.bank_account_id
   WHERE c.provider_code='syncfy'
     AND c.provider_user_ref=p_provider_user_ref
     AND c.provider_connection_ref=p_provider_credential_ref
     AND c.connection_status IN ('awaiting_first_sync','active')
     AND b.verification_status='verified';
$$;

CREATE OR REPLACE FUNCTION treasury.ingest_syncfy_bank_feed_event(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_account_ref text,
  p_provider_event_id text,
  p_payload_sha256 text,
  p_period_start date,
  p_period_end date,
  p_currency_code text,
  p_transactions jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM treasury.bank_data_connections c
     WHERE c.provider_code='syncfy'
       AND c.provider_user_ref=p_provider_user_ref
       AND c.provider_connection_ref=p_provider_credential_ref
       AND c.provider_account_ref=p_provider_account_ref
       AND c.connection_status IN ('awaiting_first_sync','active')
  ) THEN
    RAISE EXCEPTION 'Syncfy user is not linked to this bank account' USING ERRCODE='42501';
  END IF;
  RETURN treasury.ingest_bank_feed_webhook(
    'syncfy',p_provider_credential_ref,p_provider_account_ref,p_provider_event_id,
    'transactions.updated',p_payload_sha256,p_period_start,p_period_end,p_currency_code,
    NULL,NULL,p_transactions
  );
END;
$$;

CREATE OR REPLACE FUNCTION treasury.enqueue_syncfy_webhook(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_event_id text,
  p_event_type text,
  p_is_executing boolean,
  p_payload_sha256 text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_id uuid;
  v_inserted integer := 0;
BEGIN
  IF p_provider_user_ref IS NULL OR length(btrim(p_provider_user_ref)) NOT BETWEEN 1 AND 180
     OR p_provider_event_id IS NULL OR length(btrim(p_provider_event_id)) NOT BETWEEN 1 AND 180
     OR p_event_type NOT IN ('credential_create','credential_update','refresh')
     OR p_payload_sha256 !~ '^[a-f0-9]{64}$' THEN
    RAISE EXCEPTION 'Invalid Syncfy webhook envelope' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_user
    FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy'
     AND provider_user_ref=p_provider_user_ref
     AND connection_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown Syncfy provider user' USING ERRCODE='42501';
  END IF;

  INSERT INTO treasury.syncfy_webhook_inbox (
    organization_id,legal_entity_id,provider_user_ref,provider_credential_ref,
    provider_event_id,event_type,is_executing,payload_sha256
  ) VALUES (
    v_user.organization_id,v_user.legal_entity_id,p_provider_user_ref,
    NULLIF(p_provider_credential_ref,''),p_provider_event_id,p_event_type,p_is_executing,p_payload_sha256
  )
  ON CONFLICT (provider_event_id) DO NOTHING
  RETURNING id INTO v_id;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  RETURN jsonb_build_object(
    'accepted',true,
    'duplicate',(v_inserted=0),
    'queued',(v_inserted=1),
    'eventId',v_id
  );
END;
$$;

CREATE OR REPLACE FUNCTION treasury.claim_syncfy_webhook_events(p_limit integer DEFAULT 10)
RETURNS TABLE (
  id uuid,
  organization_id uuid,
  legal_entity_id uuid,
  provider_user_ref text,
  provider_credential_ref text,
  provider_event_id text,
  event_type text,
  is_executing boolean,
  attempt_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  RETURN QUERY
  WITH picked AS (
    SELECT e.id
      FROM treasury.syncfy_webhook_inbox e
     WHERE e.status IN ('pending','failed')
       AND e.next_attempt_at<=now()
       AND e.attempt_count<8
       AND e.provider_credential_ref IS NOT NULL
       AND e.is_executing=false
     ORDER BY e.received_at,e.id
     FOR UPDATE SKIP LOCKED
     LIMIT LEAST(GREATEST(COALESCE(p_limit,10),1),50)
  )
  UPDATE treasury.syncfy_webhook_inbox e
     SET status='processing',attempt_count=e.attempt_count+1,last_error_code=NULL
    FROM picked p
   WHERE e.id=p.id
  RETURNING e.id,e.organization_id,e.legal_entity_id,e.provider_user_ref,
            e.provider_credential_ref,e.provider_event_id,e.event_type,e.is_executing,e.attempt_count;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.finish_syncfy_webhook_event(
  p_event_id uuid,
  p_success boolean,
  p_error_code text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  UPDATE treasury.syncfy_webhook_inbox
     SET status=CASE WHEN p_success THEN 'processed'
                     WHEN attempt_count>=8 THEN 'dead_letter'
                     ELSE 'failed' END,
         next_attempt_at=CASE WHEN p_success THEN next_attempt_at
                              ELSE now() + make_interval(mins => LEAST(60, (2 ^ LEAST(attempt_count,5))::integer)) END,
         last_error_code=CASE WHEN p_success THEN NULL
                              ELSE left(COALESCE(p_error_code,'SYNC_FAILED'),80) END,
         processed_at=CASE WHEN p_success THEN now() ELSE NULL END
   WHERE id=p_event_id AND status='processing';
END;
$$;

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
AS $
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
$;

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
),
  available_balance numeric(20,6),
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
CREATE OR REPLACE FUNCTION treasury.enqueue_syncfy_webhook(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_event_id text,
  p_event_type text,
  p_is_executing boolean,
  p_payload_sha256 text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_id uuid;
  v_inserted integer := 0;
BEGIN
  IF p_provider_user_ref IS NULL OR length(btrim(p_provider_user_ref)) NOT BETWEEN 1 AND 180
     OR p_provider_event_id IS NULL OR length(btrim(p_provider_event_id)) NOT BETWEEN 1 AND 180
     OR p_event_type NOT IN ('credential_create','credential_update','refresh')
     OR p_payload_sha256 !~ '^[a-f0-9]{64}$' THEN
    RAISE EXCEPTION 'Invalid Syncfy webhook envelope' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_user
    FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy'
     AND provider_user_ref=p_provider_user_ref
     AND connection_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown Syncfy provider user' USING ERRCODE='42501';
  END IF;

  INSERT INTO treasury.syncfy_webhook_inbox (
    organization_id,legal_entity_id,provider_user_ref,provider_credential_ref,
    provider_event_id,event_type,is_executing,payload_sha256
  ) VALUES (
    v_user.organization_id,v_user.legal_entity_id,p_provider_user_ref,
    NULLIF(p_provider_credential_ref,''),p_provider_event_id,p_event_type,p_is_executing,p_payload_sha256
  )
  ON CONFLICT (provider_event_id) DO NOTHING
  RETURNING id INTO v_id;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  RETURN jsonb_build_object(
    'accepted',true,
    'duplicate',(v_inserted=0),
    'queued',(v_inserted=1),
    'eventId',v_id
  );
END;
$$;

-- Claim work across tenants with SKIP LOCKED; no direct inbox table privileges are given to the Worker.
CREATE OR REPLACE FUNCTION treasury.claim_syncfy_webhook_events(p_limit integer DEFAULT 10)
RETURNS TABLE (
  id uuid,
  organization_id uuid,
  legal_entity_id uuid,
  provider_user_ref text,
  provider_credential_ref text,
  provider_event_id text,
  event_type text,
  is_executing boolean,
  attempt_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  RETURN QUERY
  WITH picked AS (
    SELECT e.id
      FROM treasury.syncfy_webhook_inbox e
     WHERE e.status IN ('pending','failed')
       AND e.next_attempt_at<=now()
       AND e.attempt_count<8
       AND e.provider_credential_ref IS NOT NULL
       AND e.is_executing=false
     ORDER BY e.received_at,e.id
     FOR UPDATE SKIP LOCKED
     LIMIT LEAST(GREATEST(COALESCE(p_limit,10),1),50)
  )
  UPDATE treasury.syncfy_webhook_inbox e
     SET status='processing',attempt_count=e.attempt_count+1,last_error_code=NULL
    FROM picked p
   WHERE e.id=p.id
  RETURNING e.id,e.organization_id,e.legal_entity_id,e.provider_user_ref,
            e.provider_credential_ref,e.provider_event_id,e.event_type,e.is_executing,e.attempt_count;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.finish_syncfy_webhook_event(
  p_event_id uuid,
  p_success boolean,
  p_error_code text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  UPDATE treasury.syncfy_webhook_inbox
     SET status=CASE WHEN p_success THEN 'processed'
                     WHEN attempt_count>=8 THEN 'dead_letter'
                     ELSE 'failed' END,
         next_attempt_at=CASE WHEN p_success THEN next_attempt_at
                              ELSE now() + make_interval(mins => LEAST(60, (2 ^ LEAST(attempt_count,5))::integer)) END,
         last_error_code=CASE WHEN p_success THEN NULL
                              ELSE left(COALESCE(p_error_code,'SYNC_FAILED'),80) END,
         processed_at=CASE WHEN p_success THEN now() ELSE NULL END
   WHERE id=p_event_id AND status='processing';
END;
$$;

CREATE OR REPLACE FUNCTION treasury.upsert_syncfy_credential_snapshot(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_site_name text,
  p_institution_name text,
  p_credential_status text,
  p_is_two_factor_required boolean,
  p_last_provider_refresh_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_id uuid;
BEGIN
  SELECT * INTO v_user FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy' AND provider_user_ref=p_provider_user_ref AND connection_status='active';
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown Syncfy user' USING ERRCODE='42501'; END IF;
  INSERT INTO treasury.bank_feed_provider_credentials (
    organization_id,provider_user_id,provider_credential_ref,site_name,institution_name,
    credential_status,is_two_factor_required,last_provider_refresh_at,last_discovered_at
  ) VALUES (
    v_user.organization_id,v_user.id,p_provider_credential_ref,left(p_site_name,180),left(p_institution_name,180),
    p_credential_status,p_is_two_factor_required,p_last_provider_refresh_at,now()
  )
  ON CONFLICT (organization_id,provider_user_id,provider_credential_ref) DO UPDATE
    SET site_name=EXCLUDED.site_name,
        institution_name=EXCLUDED.institution_name,
        credential_status=EXCLUDED.credential_status,
        is_two_factor_required=EXCLUDED.is_two_factor_required,
        last_provider_refresh_at=COALESCE(EXCLUDED.last_provider_refresh_at,treasury.bank_feed_provider_credentials.last_provider_refresh_at),
        last_discovered_at=now(),
        updated_at=now()
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.upsert_syncfy_provider_accounts(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_accounts jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_credential treasury.bank_feed_provider_credentials%ROWTYPE;
  v_count integer := 0;
BEGIN
  SELECT * INTO v_user FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy' AND provider_user_ref=p_provider_user_ref AND connection_status='active';
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown Syncfy user' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_credential FROM treasury.bank_feed_provider_credentials
   WHERE organization_id=v_user.organization_id AND provider_user_id=v_user.id
     AND provider_credential_ref=p_provider_credential_ref;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown Syncfy credential' USING ERRCODE='42501'; END IF;
  IF jsonb_typeof(p_accounts)<>'array' OR jsonb_array_length(p_accounts)>200 THEN
    RAISE EXCEPTION 'Invalid Syncfy accounts collection' USING ERRCODE='22023';
  END IF;

  INSERT INTO treasury.bank_feed_provider_accounts (
    organization_id,legal_entity_id,provider_user_id,provider_credential_id,provider_account_ref,
    bank_name,account_name,account_reference_masked,currency_code,available_balance,
    mapping_status,mapped_bank_account_id
  )
  SELECT v_user.organization_id,v_user.legal_entity_id,v_user.id,v_credential.id,
         x.provider_account_ref,left(x.bank_name,180),left(x.account_name,180),
         x.account_reference_masked,x.currency_code,x.available_balance,
         COALESCE(existing.mapping_status,'pending_mapping'),
         existing.mapped_bank_account_id
    FROM jsonb_to_recordset(p_accounts) AS x(
      provider_account_ref text,
      bank_name text,
      account_name text,
      account_reference_masked text,
      currency_code text,
      available_balance numeric
    )
    LEFT JOIN treasury.bank_feed_provider_accounts existing
      ON existing.organization_id=v_user.organization_id
     AND existing.provider_credential_id=v_credential.id
     AND existing.provider_account_ref=x.provider_account_ref
  ON CONFLICT (organization_id,provider_credential_id,provider_account_ref) DO UPDATE
    SET bank_name=EXCLUDED.bank_name,
        account_name=EXCLUDED.account_name,
        account_reference_masked=EXCLUDED.account_reference_masked,
        currency_code=EXCLUDED.currency_code,
        available_balance=EXCLUDED.available_balance,
        last_seen_at=now();
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.list_syncfy_mapped_accounts(
  p_provider_user_ref text,
  p_provider_credential_ref text
)
RETURNS TABLE (
  organization_id uuid,
  legal_entity_id uuid,
  bank_account_id uuid,
  provider_credential_ref text,
  provider_account_ref text,
  currency_code text,
  last_successful_sync_at timestamptz
)
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
  SELECT c.organization_id,c.legal_entity_id,c.bank_account_id,c.provider_connection_ref,
         c.provider_account_ref,b.currency_code::text,c.last_successful_sync_at
    FROM treasury.bank_data_connections c
    JOIN treasury.bank_accounts b
      ON b.organization_id=c.organization_id AND b.id=c.bank_account_id
   WHERE c.provider_code='syncfy'
     AND c.provider_user_ref=p_provider_user_ref
     AND c.provider_connection_ref=p_provider_credential_ref
     AND c.connection_status IN ('awaiting_first_sync','active')
     AND b.verification_status='verified';
$$;

CREATE OR REPLACE FUNCTION treasury.ingest_syncfy_bank_feed_event(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_account_ref text,
  p_provider_event_id text,
  p_payload_sha256 text,
  p_period_start date,
  p_period_end date,
  p_currency_code text,
  p_transactions jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM treasury.bank_data_connections c
     WHERE c.provider_code='syncfy'
       AND c.provider_user_ref=p_provider_user_ref
       AND c.provider_connection_ref=p_provider_credential_ref
       AND c.provider_account_ref=p_provider_account_ref
       AND c.connection_status IN ('awaiting_first_sync','active')
  ) THEN
    RAISE EXCEPTION 'Syncfy user is not linked to this bank account' USING ERRCODE='42501';
  END IF;
  RETURN treasury.ingest_bank_feed_webhook(
    'syncfy',p_provider_credential_ref,p_provider_account_ref,p_provider_event_id,
    'transactions.updated',p_payload_sha256,p_period_start,p_period_end,p_currency_code,
    NULL,NULL,p_transactions
  );
END;
$$;

CREATE OR REPLACE FUNCTION treasury.enqueue_syncfy_webhook(
  p_provider_user_ref text,
  p_provider_credential_ref text,
  p_provider_event_id text,
  p_event_type text,
  p_is_executing boolean,
  p_payload_sha256 text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
DECLARE
  v_user treasury.bank_feed_provider_users%ROWTYPE;
  v_id uuid;
  v_inserted integer := 0;
BEGIN
  IF p_provider_user_ref IS NULL OR length(btrim(p_provider_user_ref)) NOT BETWEEN 1 AND 180
     OR p_provider_event_id IS NULL OR length(btrim(p_provider_event_id)) NOT BETWEEN 1 AND 180
     OR p_event_type NOT IN ('credential_create','credential_update','refresh')
     OR p_payload_sha256 !~ '^[a-f0-9]{64}$' THEN
    RAISE EXCEPTION 'Invalid Syncfy webhook envelope' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_user
    FROM treasury.bank_feed_provider_users
   WHERE provider_code='syncfy'
     AND provider_user_ref=p_provider_user_ref
     AND connection_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown Syncfy provider user' USING ERRCODE='42501';
  END IF;

  INSERT INTO treasury.syncfy_webhook_inbox (
    organization_id,legal_entity_id,provider_user_ref,provider_credential_ref,
    provider_event_id,event_type,is_executing,payload_sha256
  ) VALUES (
    v_user.organization_id,v_user.legal_entity_id,p_provider_user_ref,
    NULLIF(p_provider_credential_ref,''),p_provider_event_id,p_event_type,p_is_executing,p_payload_sha256
  )
  ON CONFLICT (provider_event_id) DO NOTHING
  RETURNING id INTO v_id;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  RETURN jsonb_build_object(
    'accepted',true,
    'duplicate',(v_inserted=0),
    'queued',(v_inserted=1),
    'eventId',v_id
  );
END;
$$;

CREATE OR REPLACE FUNCTION treasury.claim_syncfy_webhook_events(p_limit integer DEFAULT 10)
RETURNS TABLE (
  id uuid,
  organization_id uuid,
  legal_entity_id uuid,
  provider_user_ref text,
  provider_credential_ref text,
  provider_event_id text,
  event_type text,
  is_executing boolean,
  attempt_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  RETURN QUERY
  WITH picked AS (
    SELECT e.id
      FROM treasury.syncfy_webhook_inbox e
     WHERE e.status IN ('pending','failed')
       AND e.next_attempt_at<=now()
       AND e.attempt_count<8
       AND e.provider_credential_ref IS NOT NULL
       AND e.is_executing=false
     ORDER BY e.received_at,e.id
     FOR UPDATE SKIP LOCKED
     LIMIT LEAST(GREATEST(COALESCE(p_limit,10),1),50)
  )
  UPDATE treasury.syncfy_webhook_inbox e
     SET status='processing',attempt_count=e.attempt_count+1,last_error_code=NULL
    FROM picked p
   WHERE e.id=p.id
  RETURNING e.id,e.organization_id,e.legal_entity_id,e.provider_user_ref,
            e.provider_credential_ref,e.provider_event_id,e.event_type,e.is_executing,e.attempt_count;
END;
$$;

CREATE OR REPLACE FUNCTION treasury.finish_syncfy_webhook_event(
  p_event_id uuid,
  p_success boolean,
  p_error_code text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury
SET row_security = off
AS $$
BEGIN
  UPDATE treasury.syncfy_webhook_inbox
     SET status=CASE WHEN p_success THEN 'processed'
                     WHEN attempt_count>=8 THEN 'dead_letter'
                     ELSE 'failed' END,
         next_attempt_at=CASE WHEN p_success THEN next_attempt_at
                              ELSE now() + make_interval(mins => LEAST(60, (2 ^ LEAST(attempt_count,5))::integer)) END,
         last_error_code=CASE WHEN p_success THEN NULL
                              ELSE left(COALESCE(p_error_code,'SYNC_FAILED'),80) END,
         processed_at=CASE WHEN p_success THEN now() ELSE NULL END
   WHERE id=p_event_id AND status='processing';
END;
$$;

REVOKE ALL ON FUNCTION treasury.enqueue_syncfy_webhook(text,text,text,text,boolean,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.claim_syncfy_webhook_events(integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.finish_syncfy_webhook_event(uuid,boolean,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.upsert_syncfy_credential_snapshot(text,text,text,text,text,boolean,timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.upsert_syncfy_provider_accounts(text,text,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.list_syncfy_mapped_accounts(text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION treasury.ingest_syncfy_bank_feed_event(text,text,text,text,text,date,date,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION treasury.enqueue_syncfy_webhook(text,text,text,text,boolean,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.claim_syncfy_webhook_events(integer) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.finish_syncfy_webhook_event(uuid,boolean,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.upsert_syncfy_credential_snapshot(text,text,text,text,text,boolean,timestamptz) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.upsert_syncfy_provider_accounts(text,text,jsonb) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.list_syncfy_mapped_accounts(text,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION treasury.ingest_syncfy_bank_feed_event(text,text,text,text,text,date,date,text,jsonb) TO nodaltra_api_runtime;

COMMIT;
