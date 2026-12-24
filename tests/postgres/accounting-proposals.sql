\set ON_ERROR_STOP on
DO $$
DECLARE
  v_rel oid;
  v_rls boolean;
  v_force boolean;
BEGIN
  IF to_regclass('accounting.accounting_proposals') IS NULL THEN
    RAISE EXCEPTION 'Missing persisted accounting proposals';
  END IF;
  IF to_regclass('accounting.proposal_review_events') IS NULL THEN
    RAISE EXCEPTION 'Missing append-only proposal review history';
  END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid=to_regclass('accounting.accounting_proposals');
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Proposal table must enforce tenant row-level policy';
  END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid=to_regclass('accounting.proposal_review_events');
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Review-event table must enforce tenant row-level policy';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname='accounting' AND tablename='accounting_proposals'
       AND policyname='accounting_proposals_insert'
  ) THEN RAISE EXCEPTION 'Missing proposal insertion policy'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname='accounting' AND tablename='proposal_review_events'
       AND policyname='proposal_review_events_insert'
  ) THEN RAISE EXCEPTION 'Missing review-event insertion policy'; END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','accounting.accounting_proposals','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','accounting.accounting_proposals','INSERT')
     OR NOT has_table_privilege('nodaltra_api_runtime','accounting.accounting_proposals','UPDATE') THEN
    RAISE EXCEPTION 'API role is missing proposal lifecycle privileges'; END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','accounting.proposal_review_events','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','accounting.proposal_review_events','INSERT') THEN
    RAISE EXCEPTION 'API role is missing proposal history privileges'; END IF;

  IF has_table_privilege('nodaltra_api_runtime','accounting.proposal_review_events','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','accounting.proposal_review_events','DELETE') THEN
    RAISE EXCEPTION 'Review history must remain append-only for the API role'; END IF;

  IF has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','DELETE') THEN
    RAISE EXCEPTION 'Proposal API must not be able to post or mutate journal entries'; END IF;

  RAISE NOTICE 'Accounting proposal persistence checks passed';
END $$;
