\set ON_ERROR_STOP on
DO $$
DECLARE
  v_rls boolean;
  v_force boolean;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='treasury' AND table_name='bank_accounts' AND column_name='created_by'
  ) THEN RAISE EXCEPTION 'Missing bank account creator attribution'; END IF;

  IF to_regclass('treasury.bank_account_verification_events') IS NULL THEN
    RAISE EXCEPTION 'Missing human bank account verification history';
  END IF;

  SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
    FROM pg_class WHERE oid='treasury.bank_account_verification_events'::regclass;
  IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Bank account verification history must enforce tenant row-level policy'; END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_accounts','INSERT')
     OR NOT has_column_privilege('nodaltra_api_runtime','treasury.bank_accounts','verification_status','UPDATE') THEN
    RAISE EXCEPTION 'API role is missing masked bank account registration and status transition privileges'; END IF;

  IF has_table_privilege('nodaltra_api_runtime','treasury.bank_accounts','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','treasury.bank_accounts','DELETE') THEN
    RAISE EXCEPTION 'API role must not have unrestricted bank account mutation privileges'; END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_account_verification_events','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_account_verification_events','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','treasury.bank_account_verification_events','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','treasury.bank_account_verification_events','DELETE') THEN
    RAISE EXCEPTION 'Bank account verification history must be append-only for the API role'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM security.role_permissions
     WHERE role_key='accountant' AND permission_key='treasury.account.manage' AND effect='allow'
  ) THEN RAISE EXCEPTION 'Accountant role is missing masked account registration permission'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM security.role_permissions
     WHERE role_key='reviewer' AND permission_key='treasury.account.verify' AND effect='allow'
  ) THEN RAISE EXCEPTION 'Reviewer role is missing separate bank account verification permission'; END IF;

  RAISE NOTICE 'Bank account registration and human verification checks passed';
END $$;
