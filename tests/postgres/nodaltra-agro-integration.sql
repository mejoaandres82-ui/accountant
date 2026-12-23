\set ON_ERROR_STOP on
BEGIN;

DO $$
DECLARE
  v_org uuid := gen_random_uuid();
  v_entity uuid := gen_random_uuid();
  v_source_tenant uuid := gen_random_uuid();
  v_trace uuid := gen_random_uuid();
  v_event_id text := 'ci-agro-event-001';
  v_result record;
  v_duplicate record;
  v_status text;
BEGIN
  INSERT INTO tenancy.organizations (id,legal_name,slug,status)
  VALUES (v_org,'Agro CI Organization','agro-ci-'||left(replace(v_org::text,'-',''),12),'active');

  INSERT INTO tenancy.legal_entities (
    id,organization_id,legal_name,rfc,entity_type,functional_currency,
    accounting_framework,status,effective_from
  )
  VALUES (
    v_entity,v_org,'Agro CI Legal Entity','XAXX010101000','corporation',
    'MXN','NIF','active',DATE '2026-01-01'
  );

  INSERT INTO integrations.nodaltra_agro_connections (
    organization_id,legal_entity_id,source_tenant_id,token_hash,status
  )
  VALUES (v_org,v_entity,v_source_tenant,repeat('a',64),'active');

  PERFORM 1 FROM integrations.get_nodaltra_agro_connection(repeat('a',64),v_source_tenant);
  IF NOT FOUND THEN RAISE EXCEPTION 'Fresh connection token did not verify against its mapped Agro tenant'; END IF;

  SELECT * INTO v_result
    FROM integrations.ingest_nodaltra_agro_event(
      repeat('a',64),v_source_tenant,v_event_id,'agro.marketplace_settlement_issued',
      TIMESTAMPTZ '2026-12-23T12:00:00Z','Liquidación de compraventa B2B',
      'sale',DATE '2026-12-23','MXN',12500.50,
      '{"sourceRecordType":"marketplace_settlement","sourceRecordId":"fixture-001"}'::jsonb,
      repeat('b',64),v_trace
    );

  IF v_result.duplicate OR v_result.inbox_event_id IS NULL
     OR v_result.economic_event_id IS NULL OR v_result.transaction_id IS NULL
     OR v_result.organization_id <> v_org OR v_result.legal_entity_id <> v_entity THEN
    RAISE EXCEPTION 'First Agro event was not ingested into the mapped organization';
  END IF;

  SELECT status INTO v_status
    FROM operations.transactions
   WHERE id=v_result.transaction_id AND organization_id=v_org;
  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Agro imports must enter Accounting as draft transactions, got %',v_status;
  END IF;

  IF EXISTS (
    SELECT 1 FROM accounting.journal_entries
    WHERE transaction_id=v_result.transaction_id AND organization_id=v_org
  ) THEN
    RAISE EXCEPTION 'Agro ingestion must never auto-create a journal entry';
  END IF;

  SELECT * INTO v_duplicate
    FROM integrations.ingest_nodaltra_agro_event(
      repeat('a',64),v_source_tenant,v_event_id,'agro.marketplace_settlement_issued',
      TIMESTAMPTZ '2026-12-23T12:00:00Z','Liquidación de compraventa B2B',
      'sale',DATE '2026-12-23','MXN',12500.50,
      '{"sourceRecordType":"marketplace_settlement","sourceRecordId":"fixture-001"}'::jsonb,
      repeat('b',64),v_trace
    );

  IF NOT v_duplicate.duplicate
     OR v_duplicate.inbox_event_id <> v_result.inbox_event_id
     OR v_duplicate.economic_event_id <> v_result.economic_event_id
     OR v_duplicate.transaction_id <> v_result.transaction_id THEN
    RAISE EXCEPTION 'Repeated identical event was not idempotent';
  END IF;

  BEGIN
    PERFORM *
      FROM integrations.ingest_nodaltra_agro_event(
        repeat('a',64),v_source_tenant,v_event_id,'agro.marketplace_settlement_issued',
        TIMESTAMPTZ '2026-12-23T12:00:00Z','Different payload',
        'sale',DATE '2026-12-23','MXN',12500.50,
        '{"sourceRecordType":"different"}'::jsonb,
        repeat('c',64),v_trace
      );
    RAISE EXCEPTION 'Reused event ID with a different payload should fail';
  EXCEPTION WHEN SQLSTATE '22000' THEN
    NULL;
  END;

  UPDATE integrations.nodaltra_agro_connections
     SET status='revoked',token_hash=repeat('0',64)
   WHERE source_tenant_id=v_source_tenant;

  IF EXISTS (SELECT 1 FROM integrations.get_nodaltra_agro_connection(repeat('a',64),v_source_tenant)) THEN
    RAISE EXCEPTION 'Revoked credential must fail connection verification';
  END IF;

  BEGIN
    PERFORM *
      FROM integrations.ingest_nodaltra_agro_event(
        repeat('a',64),v_source_tenant,'ci-agro-event-002','agro.input_purchase',
        TIMESTAMPTZ '2026-12-23T12:00:00Z','Compra de insumos',
        'purchase',DATE '2026-12-23','MXN',1000.00,
        '{"sourceRecordType":"input_transaction"}'::jsonb,
        repeat('d',64),v_trace
      );
    RAISE EXCEPTION 'Revoked credential should fail closed';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    NULL;
  END;

  RAISE NOTICE 'NODALTRA_AGRO_ACCOUNTING_INGESTION=PASS';
END $$;

ROLLBACK;
