\set ON_ERROR_STOP on
DO $$
DECLARE
  v_rls boolean;
  v_force boolean;
  v_nullable text;
  v_function_oid oid;
BEGIN
  IF to_regclass('treasury.bank_data_connections') IS NULL
     OR to_regclass('treasury.bank_feed_webhook_events') IS NULL THEN
    RAISE EXCEPTION 'Automatic bank feed connection and webhook event tables must exist';
  END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid='treasury.bank_data_connections'::regclass;
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Bank feed connections must enforce tenant RLS';
  END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid='treasury.bank_feed_webhook_events'::regclass;
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Bank feed webhook event history must enforce tenant RLS';
  END IF;

  SELECT is_nullable INTO v_nullable
    FROM information_schema.columns
   WHERE table_schema='treasury' AND table_name='bank_statement_batches'
     AND column_name='opening_balance';
  IF v_nullable IS DISTINCT FROM 'YES' THEN
    RAISE EXCEPTION 'Provider feeds without statement balance snapshots must be representable without fabricated balances';
  END IF;
  SELECT is_nullable INTO v_nullable
    FROM information_schema.columns
   WHERE table_schema='treasury' AND table_name='bank_statement_batches'
     AND column_name='closing_balance';
  IF v_nullable IS DISTINCT FROM 'YES' THEN
    RAISE EXCEPTION 'Provider feed closing balance must remain nullable unless supplied by source';
  END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_data_connections','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_data_connections','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','treasury.bank_feed_webhook_events','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','treasury.bank_feed_webhook_events','UPDATE') THEN
    RAISE EXCEPTION 'Bank feed connection CRUD and append-only webhook ingestion privileges are not least-privilege';
  END IF;

  IF has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','UPDATE') THEN
    RAISE EXCEPTION 'Automatic bank feed ingestion must not gain general-ledger posting privileges';
  END IF;

  SELECT p.oid INTO v_function_oid
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='treasury' AND p.proname='ingest_bank_feed_webhook';
  IF v_function_oid IS NULL OR NOT (SELECT prosecdef FROM pg_proc WHERE oid=v_function_oid) THEN
    RAISE EXCEPTION 'Bank webhook ingestion must be encapsulated in its restricted SECURITY DEFINER function';
  END IF;
  IF NOT has_function_privilege(
    'nodaltra_api_runtime',
    'treasury.ingest_bank_feed_webhook(text,text,text,text,text,text,date,date,text,numeric,numeric,jsonb)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Runtime role cannot execute the provider event ingestion function';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='treasury' AND table_name='bank_data_connections'
       AND column_name IN ('bank_username','bank_password','access_token','refresh_token','provider_api_key')
  ) THEN
    RAISE EXCEPTION 'Raw bank credentials and provider tokens must never be persisted in bank connection rows';
  END IF;

  RAISE NOTICE 'Automatic bank feed RLS, append-only event, consent and no-posting checks passed';
END $$;
