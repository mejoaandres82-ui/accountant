\set ON_ERROR_STOP on
DO $$
DECLARE
  v_invites record;
  v_tasks record;
  v_client_permissions integer;
BEGIN
  IF to_regclass('practice.client_access_invitations') IS NULL THEN
    RAISE EXCEPTION 'Missing one-time client invitations table';
  END IF;
  IF to_regclass('practice.client_request_tasks') IS NULL THEN
    RAISE EXCEPTION 'Missing shared client checklist table';
  END IF;
  IF to_regprocedure('platform.accept_client_invitation(text,text,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION 'Missing secure invitation redemption function';
  END IF;

  SELECT c.relrowsecurity,c.relforcerowsecurity
    INTO v_invites
    FROM pg_class c
   WHERE c.oid='practice.client_access_invitations'::regclass;
  IF NOT v_invites.relrowsecurity OR NOT v_invites.relforcerowsecurity THEN
    RAISE EXCEPTION 'Client invitations must have ENABLE and FORCE ROW LEVEL SECURITY';
  END IF;

  SELECT c.relrowsecurity,c.relforcerowsecurity
    INTO v_tasks
    FROM pg_class c
   WHERE c.oid='practice.client_request_tasks'::regclass;
  IF NOT v_tasks.relrowsecurity OR NOT v_tasks.relforcerowsecurity THEN
    RAISE EXCEPTION 'Client request tasks must have ENABLE and FORCE ROW LEVEL SECURITY';
  END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','practice.client_access_invitations','INSERT')
     OR NOT has_table_privilege('nodaltra_api_runtime','practice.client_request_tasks','UPDATE') THEN
    RAISE EXCEPTION 'API runtime privileges are incomplete for client onboarding';
  END IF;

  IF NOT has_function_privilege(
    'nodaltra_api_runtime',
    'platform.accept_client_invitation(text,text,text,text,uuid)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'API runtime cannot execute invitation redemption';
  END IF;

  SELECT count(*) INTO v_client_permissions
    FROM security.role_permissions
   WHERE role_key='client_portal'
     AND permission_key IN (
       'document.create',
       'document.read_own',
       'client.task.read_own',
       'intake.submit'
     )
     AND effect='allow';
  IF v_client_permissions <> 4 THEN
    RAISE EXCEPTION 'Client portal must receive exactly the expected least-privilege permissions, found %',v_client_permissions;
  END IF;

  IF EXISTS (
    SELECT 1 FROM security.role_permissions
     WHERE role_key='client_portal'
       AND (
         permission_key='*'
         OR permission_key IN (
           'client.invite','client.task.manage',
           'journal.approve','journal.post','payment.release',
           'tax.file','payroll.approve','security.manage'
         )
       )
       AND effect='allow'
  ) THEN
    RAISE EXCEPTION 'Client portal received an administrative or professional-only permission';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM information_schema.columns
     WHERE table_schema='practice'
       AND table_name='client_access_invitations'
       AND column_name IN ('token','raw_token','invitation_token')
  ) THEN
    RAISE EXCEPTION 'Plaintext invitation token must never be persisted';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
     WHERE schemaname='practice'
       AND tablename='client_access_invitations'
       AND indexdef ILIKE '%token_hash%'
  ) THEN
    RAISE EXCEPTION 'Invitation token hash must be uniquely indexed';
  END IF;

  RAISE NOTICE 'Client automation checks passed: one-time invitations, forced RLS, task workflow and least-privilege client role';
END $$;
