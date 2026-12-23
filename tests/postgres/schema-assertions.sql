\set ON_ERROR_STOP on
DO $$
DECLARE
  v_tables integer;
  v_rls integer;
  v_force integer;
BEGIN
  SELECT count(*) INTO v_tables
  FROM information_schema.tables
  WHERE table_schema NOT IN ('pg_catalog','information_schema')
    AND table_type='BASE TABLE';

  SELECT count(*) INTO v_rls
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE c.relkind='r' AND c.relrowsecurity;

  SELECT count(*) INTO v_force
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE c.relkind='r' AND c.relforcerowsecurity;

  IF to_regclass('accounting.journal_entries') IS NULL THEN RAISE EXCEPTION 'Missing general ledger'; END IF;
  IF to_regclass('documents.documents') IS NULL THEN RAISE EXCEPTION 'Missing document intake'; END IF;
  IF to_regclass('documents.document_storage_payloads') IS NULL THEN RAISE EXCEPTION 'Missing PostgreSQL document payload storage'; END IF;
  IF to_regclass('platform_update.source_registry') IS NULL THEN RAISE EXCEPTION 'Missing M27 source registry'; END IF;
  IF to_regclass('onboarding.opening_balance_batches') IS NULL THEN RAISE EXCEPTION 'Missing Day Zero opening balances'; END IF;
  IF to_regclass('onboarding.onboarding_requirements') IS NULL THEN RAISE EXCEPTION 'Missing Day Zero requirements'; END IF;
  IF to_regclass('security.idempotency_records') IS NULL THEN RAISE EXCEPTION 'Missing idempotency records'; END IF;
  IF to_regprocedure('platform.establish_request_context(uuid,text)') IS NULL THEN RAISE EXCEPTION 'Missing request context function'; END IF;
  IF NOT (SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid='documents.document_storage_payloads'::regclass) THEN RAISE EXCEPTION 'Document payload storage must enforce RLS'; END IF;
  IF to_regprocedure('platform.has_permission(text)') IS NULL THEN RAISE EXCEPTION 'Missing permission evaluator'; END IF;
  IF v_rls < 130 THEN RAISE EXCEPTION 'RLS coverage unexpectedly low: %',v_rls; END IF;
  IF v_force < 130 THEN RAISE EXCEPTION 'FORCE RLS coverage unexpectedly low: %',v_force; END IF;

  RAISE NOTICE 'Schema checks passed: tables %, RLS %, FORCE RLS %',v_tables,v_rls,v_force;
END $$;
