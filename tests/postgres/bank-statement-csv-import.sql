\set ON_ERROR_STOP on
DO $$
DECLARE
  v_rls boolean;
  v_force boolean;
  v_nullable text;
BEGIN
  IF to_regclass('treasury.bank_account_ledger_mappings') IS NULL THEN
    RAISE EXCEPTION 'Missing bank-to-ledger account mappings';
  END IF;
  IF to_regclass('treasury.reconciliation_match_review_events') IS NULL THEN
    RAISE EXCEPTION 'Missing reconciliation match review history';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='treasury' AND table_name='bank_statement_batches'
       AND column_name='source_sha256'
  ) THEN RAISE EXCEPTION 'Missing statement source hash'; END IF;

  SELECT is_nullable INTO v_nullable
    FROM information_schema.columns
   WHERE table_schema='treasury' AND table_name='bank_statement_batches'
     AND column_name='source_document_id';
  IF v_nullable IS DISTINCT FROM 'YES' THEN
    RAISE EXCEPTION 'CSV import without object storage must permit a null binary document reference';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname='fk_bank_transactions_source_batch'
       AND conrelid='treasury.bank_transactions'::regclass
  ) THEN RAISE EXCEPTION 'Bank movement rows must reference a statement batch'; END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid='treasury.bank_account_ledger_mappings'::regclass;
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Bank ledger mapping must enforce tenant row-level policy'; END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid='treasury.reconciliation_match_review_events'::regclass;
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Match review history must enforce tenant row-level policy'; END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_accounts','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_statement_batches','INSERT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_transactions','INSERT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.reconciliation_matches','INSERT') THEN
    RAISE EXCEPTION 'API role is missing treasury import privileges'; END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','accounting.chart_accounts','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','operations.transactions','SELECT') THEN
    RAISE EXCEPTION 'API role is missing read access to the accounting comparison source'; END IF;

  IF has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','UPDATE') THEN
    RAISE EXCEPTION 'CSV reconciliation API must never write general-ledger entries or lines'; END IF;

  IF has_table_privilege('nodaltra_api_runtime','treasury.reconciliation_match_review_events','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','treasury.reconciliation_match_review_events','DELETE') THEN
    RAISE EXCEPTION 'Reconciliation review history must remain append-only'; END IF;

  RAISE NOTICE 'Bank statement CSV and ledger mapping checks passed';
END $$;
