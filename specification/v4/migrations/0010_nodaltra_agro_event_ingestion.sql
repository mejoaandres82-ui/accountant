-- NODALTRA Accounting OS — inbound NODALTRA Agro integration.
-- Per-Agro-tenant credentials, replay-safe inbox and draft-only financial intake.
BEGIN;

CREATE TABLE IF NOT EXISTS integrations.nodaltra_agro_connections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  source_tenant_id uuid NOT NULL,
  token_hash char(64) NOT NULL CHECK (token_hash ~ '^[a-f0-9]{64}$'),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz,
  last_event_at timestamptz,
  CONSTRAINT fk_nodaltra_agro_connection_legal_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT uq_nodaltra_agro_source_tenant UNIQUE (source_tenant_id),
  CONSTRAINT uq_nodaltra_agro_connection_org_id UNIQUE (organization_id,id)
);

CREATE INDEX IF NOT EXISTS ix_nodaltra_agro_connections_org
  ON integrations.nodaltra_agro_connections (organization_id,status,created_at DESC);

ALTER TABLE integrations.nodaltra_agro_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE integrations.nodaltra_agro_connections FORCE ROW LEVEL SECURITY;

CREATE POLICY nodaltra_agro_connection_tenant
  ON integrations.nodaltra_agro_connections
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

-- Only the SECURITY DEFINER ingestion function's owner may resolve token hashes globally.
CREATE POLICY nodaltra_agro_connection_auth_lookup
  ON integrations.nodaltra_agro_connections
  FOR SELECT TO nodaltra_schema_owner
  USING (true);

CREATE POLICY nodaltra_agro_connection_auth_update
  ON integrations.nodaltra_agro_connections
  FOR UPDATE TO nodaltra_schema_owner
  USING (true)
  WITH CHECK (true);

CREATE UNIQUE INDEX IF NOT EXISTS uq_agro_source_economic_event
  ON operations.economic_events (organization_id,source_system,source_reference)
  WHERE source_system='nodaltra_agro' AND source_reference IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_agro_source_transaction_idempotency
  ON operations.transactions (organization_id,idempotency_key)
  WHERE idempotency_key LIKE 'nodaltra_agro:%';

GRANT USAGE ON SCHEMA integrations,operations,security,audit,tenancy TO nodaltra_schema_owner;
GRANT SELECT,INSERT,UPDATE ON integrations.nodaltra_agro_connections TO nodaltra_api_runtime;
GRANT SELECT,UPDATE ON integrations.nodaltra_agro_connections TO nodaltra_schema_owner;
GRANT SELECT ON tenancy.organizations,tenancy.legal_entities TO nodaltra_schema_owner;
GRANT SELECT,INSERT,UPDATE ON integrations.inbox_events TO nodaltra_schema_owner;
GRANT SELECT,INSERT ON operations.economic_events,operations.transactions TO nodaltra_schema_owner;
GRANT INSERT ON audit.audit_events,security.events TO nodaltra_schema_owner;

CREATE OR REPLACE FUNCTION integrations.ingest_nodaltra_agro_event(
  p_token_hash text,
  p_source_tenant_id uuid,
  p_external_event_id text,
  p_event_type text,
  p_occurred_at timestamptz,
  p_description text,
  p_transaction_type text,
  p_transaction_date date,
  p_currency_code text,
  p_gross_amount numeric,
  p_payload jsonb,
  p_payload_hash text,
  p_trace_id uuid
)
RETURNS TABLE (
  duplicate boolean,
  inbox_event_id uuid,
  economic_event_id uuid,
  transaction_id uuid,
  organization_id uuid,
  legal_entity_id uuid
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, integrations, operations, tenancy, audit, security, platform
AS $$
DECLARE
  v_connection integrations.nodaltra_agro_connections%ROWTYPE;
  v_inbox_id uuid;
  v_existing_hash char(64);
  v_economic_event_id uuid;
  v_transaction_id uuid;
  v_inserted integer;
BEGIN
  IF p_token_hash !~ '^[a-f0-9]{64}$'
     OR p_source_tenant_id IS NULL
     OR p_external_event_id IS NULL
     OR length(p_external_event_id) NOT BETWEEN 1 AND 128
     OR p_payload_hash !~ '^[a-f0-9]{64}$'
     OR p_payload IS NULL
     OR pg_column_size(p_payload)>16384 THEN
    RAISE EXCEPTION 'Invalid NODALTRA Agro integration envelope' USING ERRCODE='22023';
  END IF;

  IF p_event_type NOT IN (
    'agro.input_purchase',
    'agro.loss_recorded',
    'agro.marketplace_settlement_issued',
    'agro.marketplace_payment_confirmed'
  ) THEN
    RAISE EXCEPTION 'Unsupported NODALTRA Agro event type' USING ERRCODE='22023';
  END IF;

  IF p_transaction_type NOT IN ('purchase','inventory_loss','sale','customer_receipt')
     OR p_currency_code <> 'MXN'
     OR p_gross_amount IS NULL
     OR p_gross_amount <= 0
     OR p_gross_amount > 99999999999999.999999
     OR p_transaction_date IS NULL
     OR p_occurred_at IS NULL
     OR p_description IS NULL
     OR length(btrim(p_description)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'Invalid financial values in NODALTRA Agro event' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_connection
    FROM integrations.nodaltra_agro_connections c
   WHERE c.token_hash=p_token_hash
     AND c.source_tenant_id=p_source_tenant_id
     AND c.status='active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NODALTRA Agro integration credential is invalid or revoked' USING ERRCODE='42501';
  END IF;

  -- Establish the resolved organization context before any organization-RLS table is read.
  PERFORM set_config('app.organization_id',v_connection.organization_id::text,true);

  IF NOT EXISTS (
    SELECT 1 FROM tenancy.legal_entities le
    JOIN tenancy.organizations o ON o.id=le.organization_id
    WHERE le.organization_id=v_connection.organization_id
      AND le.id=v_connection.legal_entity_id
      AND le.status='active'
      AND o.status='active'
  ) THEN
    RAISE EXCEPTION 'Mapped accounting legal entity is not active' USING ERRCODE='42501';
  END IF;

  INSERT INTO integrations.inbox_events (
    organization_id,provider,external_event_id,payload_hash,status
  )
  VALUES (
    v_connection.organization_id,'nodaltra_agro',p_external_event_id,p_payload_hash,'received'
  )
  ON CONFLICT ON CONSTRAINT uq_inbox_events_organization_id_provider_external_event DO NOTHING
  RETURNING id INTO v_inbox_id;

  IF v_inbox_id IS NULL THEN
    SELECT i.id,i.payload_hash
      INTO v_inbox_id,v_existing_hash
      FROM integrations.inbox_events i
     WHERE i.organization_id=v_connection.organization_id
       AND i.provider='nodaltra_agro'
       AND i.external_event_id=p_external_event_id;

    IF v_existing_hash IS DISTINCT FROM p_payload_hash THEN
      RAISE EXCEPTION 'External event ID was already used with a different payload' USING ERRCODE='22000';
    END IF;

    SELECT e.id INTO v_economic_event_id
      FROM operations.economic_events e
     WHERE e.organization_id=v_connection.organization_id
       AND e.source_system='nodaltra_agro'
       AND e.source_reference=p_external_event_id;

    SELECT t.id INTO v_transaction_id
      FROM operations.transactions t
     WHERE t.organization_id=v_connection.organization_id
       AND t.idempotency_key='nodaltra_agro:'||p_external_event_id;

    RETURN QUERY SELECT true,v_inbox_id,v_economic_event_id,v_transaction_id,
      v_connection.organization_id,v_connection.legal_entity_id;
    RETURN;
  END IF;

  INSERT INTO operations.economic_events (
    organization_id,legal_entity_id,event_type,occurred_at,description,
    source_system,source_reference,status
  )
  VALUES (
    v_connection.organization_id,v_connection.legal_entity_id,p_event_type,p_occurred_at,
    btrim(p_description),'nodaltra_agro',p_external_event_id,'captured'
  )
  RETURNING id INTO v_economic_event_id;

  INSERT INTO operations.transactions (
    organization_id,legal_entity_id,economic_event_id,transaction_type,
    transaction_number,transaction_date,currency_code,gross_amount,status,
    idempotency_key,config_snapshot,created_by
  )
  VALUES (
    v_connection.organization_id,v_connection.legal_entity_id,v_economic_event_id,
    p_transaction_type,'AGRO-'||left(regexp_replace(p_external_event_id,'[^A-Za-z0-9-]','','g'),32),
    p_transaction_date,'MXN',p_gross_amount,'draft',
    'nodaltra_agro:'||p_external_event_id,
    jsonb_build_object(
      'sourceSystem','nodaltra_agro',
      'sourceEventId',p_external_event_id,
      'sourceEventType',p_event_type,
      'sourcePayload',p_payload,
      'accountingTreatment','requires_professional_review',
      'autoPosted',false
    ),
    NULL
  )
  RETURNING id INTO v_transaction_id;

  UPDATE integrations.inbox_events AS inbox
     SET status='processed',processed_at=now()
   WHERE inbox.id=v_inbox_id AND inbox.organization_id=v_connection.organization_id;

  UPDATE integrations.nodaltra_agro_connections AS connection
     SET last_seen_at=now(),last_event_at=p_occurred_at,updated_at=now()
   WHERE connection.id=v_connection.id AND connection.organization_id=v_connection.organization_id;

  INSERT INTO audit.audit_events (
    organization_id,actor_type,actor_id,action,resource_type,resource_id,
    after_hash,trace_id,metadata
  )
  VALUES (
    v_connection.organization_id,'service',v_connection.id::text,'agro.event_ingested',
    'economic_event',v_economic_event_id,p_payload_hash,p_trace_id,
    jsonb_build_object('provider','nodaltra_agro','externalEventId',p_external_event_id,
      'eventType',p_event_type,'transactionId',v_transaction_id,'autoPosted',false)
  );

  INSERT INTO security.events (
    organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata
  )
  VALUES (
    v_connection.organization_id,'service',v_connection.id::text,'NODALTRA_AGRO_EVENT_INGESTED',
    'INFO','SUCCESS',p_external_event_id,p_trace_id,
    jsonb_build_object('eventType',p_event_type,'economicEventId',v_economic_event_id,
      'transactionId',v_transaction_id)
  );

  RETURN QUERY SELECT false,v_inbox_id,v_economic_event_id,v_transaction_id,
    v_connection.organization_id,v_connection.legal_entity_id;
END;
$$;

ALTER FUNCTION integrations.ingest_nodaltra_agro_event(
  text,uuid,text,text,timestamptz,text,text,date,text,numeric,jsonb,text,uuid
) OWNER TO nodaltra_schema_owner;
REVOKE ALL ON FUNCTION integrations.ingest_nodaltra_agro_event(
  text,uuid,text,text,timestamptz,text,text,date,text,numeric,jsonb,text,uuid
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION integrations.ingest_nodaltra_agro_event(
  text,uuid,text,text,timestamptz,text,text,date,text,numeric,jsonb,text,uuid
) TO nodaltra_api_runtime;


CREATE OR REPLACE FUNCTION integrations.get_nodaltra_agro_connection(
  p_token_hash text,
  p_source_tenant_id uuid
)
RETURNS TABLE (
  organization_id uuid,
  legal_entity_id uuid,
  source_tenant_id uuid
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, integrations
AS $agro$
  SELECT c.organization_id,c.legal_entity_id,c.source_tenant_id
    FROM integrations.nodaltra_agro_connections c
   WHERE c.token_hash=p_token_hash
     AND c.source_tenant_id=p_source_tenant_id
     AND c.status='active'
$agro$;

ALTER FUNCTION integrations.get_nodaltra_agro_connection(text,uuid) OWNER TO nodaltra_schema_owner;
REVOKE ALL ON FUNCTION integrations.get_nodaltra_agro_connection(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION integrations.get_nodaltra_agro_connection(text,uuid) TO nodaltra_api_runtime;

COMMIT;
