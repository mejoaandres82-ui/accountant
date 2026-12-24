-- NODALTRA Accounting OS — provider-neutral automatic bank feed ingestion
-- Provider credentials never enter this database. Connections store opaque provider references
-- and customer-consent metadata only. Signed provider events are ingested by a restricted function.
BEGIN;

ALTER TABLE treasury.bank_statement_batches
  ALTER COLUMN opening_balance DROP NOT NULL,
  ALTER COLUMN closing_balance DROP NOT NULL,
  ADD COLUMN ingestion_source text NOT NULL DEFAULT 'csv_upload'
    CHECK (ingestion_source IN ('csv_upload','provider_api')),
  ADD COLUMN provider_code text,
  ADD COLUMN provider_event_id text,
  ADD CONSTRAINT ck_bank_statement_provider_metadata CHECK (
    (ingestion_source='csv_upload' AND provider_code IS NULL AND provider_event_id IS NULL)
    OR
    (ingestion_source='provider_api'
      AND provider_code IS NOT NULL AND length(provider_code) BETWEEN 2 AND 40
      AND provider_event_id IS NOT NULL AND length(provider_event_id) BETWEEN 1 AND 180)
  );

CREATE TABLE IF NOT EXISTS treasury.bank_data_connections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  legal_entity_id uuid NOT NULL,
  bank_account_id uuid NOT NULL,
  provider_code text NOT NULL CHECK (provider_code ~ '^[a-z0-9][a-z0-9_-]{1,39}$'),
  provider_connection_ref text NOT NULL CHECK (length(btrim(provider_connection_ref)) BETWEEN 1 AND 180),
  provider_account_ref text NOT NULL CHECK (length(btrim(provider_account_ref)) BETWEEN 1 AND 180),
  consent_reference text NOT NULL CHECK (length(btrim(consent_reference)) BETWEEN 1 AND 180),
  consent_scopes text[] NOT NULL CHECK (consent_scopes @> ARRAY['accounts','transactions']::text[]),
  consent_granted_at timestamptz NOT NULL,
  consent_expires_at timestamptz,
  connection_status text NOT NULL DEFAULT 'awaiting_first_sync'
    CHECK (connection_status IN ('awaiting_first_sync','active','reauthorization_required','paused','revoked')),
  last_event_at timestamptz,
  last_successful_sync_at timestamptz,
  failure_count integer NOT NULL DEFAULT 0 CHECK (failure_count >= 0),
  created_by uuid NOT NULL REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  CONSTRAINT ck_bank_feed_consent_expiry CHECK (
    consent_expires_at IS NULL OR consent_expires_at > consent_granted_at
  ),
  CONSTRAINT uq_bank_data_connections_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_data_connection_account
    FOREIGN KEY (organization_id,bank_account_id)
    REFERENCES treasury.bank_accounts(organization_id,id),
  CONSTRAINT fk_bank_data_connection_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT uq_bank_data_provider_account
    UNIQUE (provider_code,provider_connection_ref,provider_account_ref)
);

CREATE INDEX IF NOT EXISTS ix_bank_data_connections_due
  ON treasury.bank_data_connections(connection_status,last_successful_sync_at)
  WHERE connection_status IN ('awaiting_first_sync','active');

ALTER TABLE treasury.bank_data_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE treasury.bank_data_connections FORCE ROW LEVEL SECURITY;
CREATE POLICY bank_data_connections_tenant
  ON treasury.bank_data_connections
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

CREATE TABLE IF NOT EXISTS treasury.bank_feed_webhook_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  connection_id uuid NOT NULL,
  provider_code text NOT NULL,
  provider_event_id text NOT NULL,
  event_type text NOT NULL,
  payload_sha256 char(64) NOT NULL CHECK (payload_sha256 ~ '^[a-f0-9]{64}$'),
  status text NOT NULL DEFAULT 'received'
    CHECK (status IN ('received','processed','duplicate','rejected','failed')),
  transaction_count integer NOT NULL DEFAULT 0 CHECK (transaction_count >= 0),
  error_code text,
  received_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  CONSTRAINT uq_bank_feed_webhook_events_provider_event UNIQUE (provider_code,provider_event_id),
  CONSTRAINT uq_bank_feed_webhook_events_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_feed_webhook_event_connection
    FOREIGN KEY (organization_id,connection_id)
    REFERENCES treasury.bank_data_connections(organization_id,id)
);

CREATE INDEX IF NOT EXISTS ix_bank_feed_webhook_events_connection
  ON treasury.bank_feed_webhook_events(organization_id,connection_id,received_at DESC);

ALTER TABLE treasury.bank_feed_webhook_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE treasury.bank_feed_webhook_events FORCE ROW LEVEL SECURITY;
CREATE POLICY bank_feed_webhook_events_tenant
  ON treasury.bank_feed_webhook_events
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

GRANT USAGE ON SCHEMA treasury TO nodaltra_api_runtime;
GRANT SELECT,INSERT ON treasury.bank_data_connections TO nodaltra_api_runtime;
GRANT UPDATE(connection_status,revoked_at,updated_at) ON treasury.bank_data_connections TO nodaltra_api_runtime;
GRANT SELECT ON treasury.bank_feed_webhook_events TO nodaltra_api_runtime;

-- Provider events are accepted only after the Worker has authenticated the signature.
-- Tenant ownership is derived from the opaque provider references; the caller cannot supply an org id.
-- The function writes only treasury ingestion data and exact review proposals. It cannot post journals.
CREATE OR REPLACE FUNCTION treasury.ingest_bank_feed_webhook(
  p_provider_code text,
  p_provider_connection_ref text,
  p_provider_account_ref text,
  p_provider_event_id text,
  p_event_type text,
  p_payload_sha256 text,
  p_period_start date,
  p_period_end date,
  p_currency_code text,
  p_opening_balance numeric,
  p_closing_balance numeric,
  p_transactions jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, treasury, accounting, operations, config, tenancy
SET row_security = off
AS $$
DECLARE
  v_connection treasury.bank_data_connections%ROWTYPE;
  v_account treasury.bank_accounts%ROWTYPE;
  v_event_id uuid;
  v_batch_id uuid;
  v_inserted integer := 0;
  v_proposed integer := 0;
  v_event_inserted integer := 0;
BEGIN
  IF p_provider_code IS NULL OR p_provider_connection_ref IS NULL OR p_provider_account_ref IS NULL
     OR p_provider_event_id IS NULL OR p_event_type <> 'transactions.updated'
     OR p_payload_sha256 !~ '^[a-f0-9]{64}$'
     OR p_period_start IS NULL OR p_period_end IS NULL OR p_period_end < p_period_start
     OR p_currency_code !~ '^[A-Z]{3}$'
     OR jsonb_typeof(p_transactions) <> 'array'
     OR jsonb_array_length(p_transactions) < 1
     OR jsonb_array_length(p_transactions) > 2000 THEN
    RAISE EXCEPTION 'Invalid bank feed event envelope' USING ERRCODE='22023';
  END IF;

  SELECT c.* INTO v_connection
    FROM treasury.bank_data_connections c
   WHERE c.provider_code=p_provider_code
     AND c.provider_connection_ref=p_provider_connection_ref
     AND c.provider_account_ref=p_provider_account_ref
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown bank feed connection' USING ERRCODE='P0002';
  END IF;
  IF v_connection.connection_status NOT IN ('awaiting_first_sync','active')
     OR (v_connection.consent_expires_at IS NOT NULL AND v_connection.consent_expires_at <= now()) THEN
    RAISE EXCEPTION 'Bank feed connection is not active or consent has expired' USING ERRCODE='42501';
  END IF;

  SELECT * INTO v_account
    FROM treasury.bank_accounts b
   WHERE b.organization_id=v_connection.organization_id
     AND b.id=v_connection.bank_account_id;
  IF NOT FOUND OR v_account.verification_status <> 'verified'
     OR v_account.legal_entity_id <> v_connection.legal_entity_id THEN
    RAISE EXCEPTION 'Linked bank account is not verified' USING ERRCODE='42501';
  END IF;
  IF v_account.currency_code::text <> p_currency_code THEN
    RAISE EXCEPTION 'Bank feed currency does not match linked account' USING ERRCODE='22023';
  END IF;

  INSERT INTO treasury.bank_feed_webhook_events
    (organization_id,connection_id,provider_code,provider_event_id,event_type,payload_sha256,status,transaction_count)
  VALUES
    (v_connection.organization_id,v_connection.id,p_provider_code,p_provider_event_id,p_event_type,p_payload_sha256,'received',jsonb_array_length(p_transactions))
  ON CONFLICT (provider_code,provider_event_id) DO NOTHING
  RETURNING id INTO v_event_id;
  GET DIAGNOSTICS v_event_inserted = ROW_COUNT;
  IF v_event_inserted=0 THEN
    RETURN jsonb_build_object('duplicate',true,'insertedMovements',0,'proposedMatches',0);
  END IF;

  INSERT INTO treasury.bank_statement_batches (
    organization_id,legal_entity_id,bank_account_id,source_document_id,
    statement_period_start,statement_period_end,opening_balance,closing_balance,
    currency_code,row_count,import_status,source_sha256,ingestion_source,provider_code,provider_event_id
  ) VALUES (
    v_connection.organization_id,v_connection.legal_entity_id,v_connection.bank_account_id,NULL,
    p_period_start,p_period_end,p_opening_balance,p_closing_balance,
    p_currency_code,jsonb_array_length(p_transactions),'provider_ingested',p_payload_sha256,
    'provider_api',p_provider_code,p_provider_event_id
  )
  ON CONFLICT (organization_id,bank_account_id,source_sha256)
    WHERE source_sha256 IS NOT NULL DO NOTHING
  RETURNING id INTO v_batch_id;

  IF v_batch_id IS NULL THEN
    UPDATE treasury.bank_feed_webhook_events
       SET status='duplicate',processed_at=now()
     WHERE id=v_event_id;
    RETURN jsonb_build_object('duplicate',true,'insertedMovements',0,'proposedMatches',0);
  END IF;

  INSERT INTO treasury.bank_transactions (
    organization_id,bank_account_id,external_reference,booking_date,value_date,
    amount,currency_code,description,source_batch_id,dedupe_key,match_status
  )
  SELECT
    v_connection.organization_id,v_connection.bank_account_id,
    NULLIF(x.reference,''),x.booking_date::date,NULLIF(x.value_date,'')::date,
    x.amount::numeric,p_currency_code,x.description,v_batch_id,x.dedupe_key,'review_required'
  FROM jsonb_to_recordset(p_transactions) AS x(
    provider_transaction_id text,
    booking_date text,
    value_date text,
    amount text,
    description text,
    reference text,
    dedupe_key text
  )
  ON CONFLICT (bank_account_id,dedupe_key) DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  -- Only one-to-one, exact reference + currency + signed amount candidates are proposed.
  -- All other movements remain in the review queue. Nothing is ever posted to the ledger.
  WITH mapping AS (
    SELECT m.ledger_account_id,m.reference_mode
      FROM treasury.bank_account_ledger_mappings m
     WHERE m.organization_id=v_connection.organization_id
       AND m.bank_account_id=v_connection.bank_account_id
       AND m.legal_entity_id=v_connection.legal_entity_id
       AND m.status='active'
       AND m.effective_from<=p_period_end
       AND (m.effective_to IS NULL OR m.effective_to>=p_period_start)
     ORDER BY m.effective_from DESC
     LIMIT 1
  ), candidates AS (
    SELECT bt.id AS bank_transaction_id,jl.id AS journal_line_id,t.id AS transaction_id,
           count(*) OVER (PARTITION BY bt.id) AS bank_candidate_count,
           count(*) OVER (PARTITION BY jl.id) AS ledger_candidate_count
      FROM treasury.bank_transactions bt
      CROSS JOIN mapping m
      JOIN config.accounting_periods ap
        ON ap.organization_id=bt.organization_id
       AND ap.legal_entity_id=v_connection.legal_entity_id
       AND bt.booking_date BETWEEN ap.starts_on AND ap.ends_on
       AND ap.status <> 'closed'
      JOIN accounting.journal_entries je
        ON je.organization_id=bt.organization_id
       AND je.legal_entity_id=v_connection.legal_entity_id
       AND je.period_id=ap.id
       AND je.status='posted'
      JOIN accounting.journal_lines jl
        ON jl.organization_id=je.organization_id
       AND jl.journal_entry_id=je.id
       AND jl.account_id=m.ledger_account_id
       AND jl.currency_code=bt.currency_code
       AND (jl.debit-jl.credit)=bt.amount
      JOIN operations.transactions t
        ON t.organization_id=je.organization_id AND t.id=je.transaction_id
     WHERE bt.organization_id=v_connection.organization_id
       AND bt.source_batch_id=v_batch_id
       AND bt.external_reference IS NOT NULL
       AND CASE WHEN m.reference_mode='entry_number'
         THEN je.entry_number=bt.external_reference
         ELSE t.transaction_number=bt.external_reference END
  )
  INSERT INTO treasury.reconciliation_matches (
    organization_id,bank_transaction_id,transaction_id,journal_line_id,
    matched_amount,match_method,confidence,status
  )
  SELECT v_connection.organization_id,c.bank_transaction_id,c.transaction_id,c.journal_line_id,
         abs(bt.amount),'provider_exact_reference_currency_amount',1.0000,'proposed'
    FROM candidates c
    JOIN treasury.bank_transactions bt ON bt.organization_id=v_connection.organization_id AND bt.id=c.bank_transaction_id
   WHERE c.bank_candidate_count=1 AND c.ledger_candidate_count=1
  ON CONFLICT (organization_id,bank_transaction_id,journal_line_id)
    WHERE status IN ('proposed','approved') DO NOTHING;
  GET DIAGNOSTICS v_proposed = ROW_COUNT;

  UPDATE treasury.bank_transactions bt
     SET match_status=CASE WHEN EXISTS (
       SELECT 1 FROM treasury.reconciliation_matches rm
        WHERE rm.organization_id=bt.organization_id
          AND rm.bank_transaction_id=bt.id AND rm.status='proposed'
     ) THEN 'proposed' ELSE 'review_required' END
   WHERE bt.organization_id=v_connection.organization_id AND bt.source_batch_id=v_batch_id;

  UPDATE treasury.bank_data_connections
     SET connection_status='active',last_event_at=now(),last_successful_sync_at=now(),
         failure_count=0,updated_at=now()
   WHERE id=v_connection.id;

  UPDATE treasury.bank_feed_webhook_events
     SET status='processed',processed_at=now()
   WHERE id=v_event_id;

  RETURN jsonb_build_object(
    'duplicate',false,'batchId',v_batch_id,
    'insertedMovements',v_inserted,'receivedMovements',jsonb_array_length(p_transactions),
    'proposedMatches',v_proposed,'postingAllowed',false
  );
END;
$$;

REVOKE ALL ON FUNCTION treasury.ingest_bank_feed_webhook(
  text,text,text,text,text,text,date,date,text,numeric,numeric,jsonb
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION treasury.ingest_bank_feed_webhook(
  text,text,text,text,text,text,date,date,text,numeric,numeric,jsonb
) TO nodaltra_api_runtime;

COMMIT;
