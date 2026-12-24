\set ON_ERROR_STOP on
DO $$
DECLARE
  v_table text;
  v_rls boolean;
  v_force boolean;
  v_exec boolean;
  v_nullable text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'treasury.bank_feed_provider_users',
    'treasury.bank_feed_provider_credentials',
    'treasury.bank_feed_provider_accounts',
    'treasury.syncfy_webhook_inbox'
  ] LOOP
    IF to_regclass(v_table) IS NULL THEN
      RAISE EXCEPTION 'Missing Syncfy integration table: %',v_table;
    END IF;
    SELECT relrowsecurity,relforcerowsecurity INTO v_rls,v_force
      FROM pg_class WHERE oid=to_regclass(v_table);
    IF v_rls IS DISTINCT FROM true OR v_force IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'Syncfy tenant table must enforce RLS and FORCE RLS: %',v_table;
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='treasury' AND table_name='bank_data_connections'
       AND column_name='provider_user_ref'
  ) THEN RAISE EXCEPTION 'Bank feed connection must be bound to its Syncfy tenant user'; END IF;

  SELECT is_nullable INTO v_nullable
    FROM information_schema.columns
   WHERE table_schema='treasury' AND table_name='bank_feed_provider_accounts'
     AND column_name='currency_code';
  IF v_nullable IS DISTINCT FROM 'YES' THEN
    RAISE EXCEPTION 'Provider accounts may omit currency; it must be confirmed before local mapping';
  END IF;

  IF NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_feed_provider_users','SELECT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_feed_provider_users','INSERT')
     OR NOT has_table_privilege('nodaltra_api_runtime','treasury.bank_feed_provider_accounts','UPDATE') THEN
    RAISE EXCEPTION 'API runtime is missing tenant-scoped Syncfy onboarding privileges';
  END IF;

  IF has_table_privilege('nodaltra_api_runtime','treasury.syncfy_webhook_inbox','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','treasury.syncfy_webhook_inbox','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','treasury.syncfy_webhook_inbox','DELETE') THEN
    RAISE EXCEPTION 'Syncfy webhook queue must be writable only through controlled database functions';
  END IF;

  SELECT prosecdef INTO v_exec FROM pg_proc
   WHERE oid='treasury.enqueue_syncfy_webhook(text,text,text,text,boolean,text)'::regprocedure;
  IF v_exec IS DISTINCT FROM true OR NOT has_function_privilege(
    'nodaltra_api_runtime',
    'treasury.enqueue_syncfy_webhook(text,text,text,text,boolean,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Webhook enqueue must be a granted SECURITY DEFINER function';
  END IF;

  SELECT prosecdef INTO v_exec FROM pg_proc
   WHERE oid='treasury.claim_syncfy_webhook_events(integer)'::regprocedure;
  IF v_exec IS DISTINCT FROM true OR NOT has_function_privilege(
    'nodaltra_api_runtime',
    'treasury.claim_syncfy_webhook_events(integer)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Cross-tenant Syncfy job claims must use a restricted SECURITY DEFINER function';
  END IF;

  SELECT prosecdef INTO v_exec FROM pg_proc
   WHERE oid='treasury.revoke_syncfy_credential(text,text)'::regprocedure;
  IF v_exec IS DISTINCT FROM true OR NOT has_function_privilege(
    'nodaltra_api_runtime',
    'treasury.revoke_syncfy_credential(text,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Syncfy credential revocation must be a tenant-bound SECURITY DEFINER function';
  END IF;

  SELECT prosecdef INTO v_exec FROM pg_proc
   WHERE oid='treasury.enqueue_due_syncfy_webhook_events(integer)'::regprocedure;
  IF v_exec IS DISTINCT FROM true OR NOT has_function_privilege(
    'nodaltra_api_runtime',
    'treasury.enqueue_due_syncfy_webhook_events(integer)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Daily Syncfy recovery sweep must be a restricted SECURITY DEFINER function';
  END IF;

  PERFORM treasury.enqueue_due_syncfy_webhook_events(10);

  SELECT prosecdef INTO v_exec FROM pg_proc
   WHERE oid='treasury.ingest_syncfy_bank_feed_event(text,text,text,text,text,date,date,text,jsonb)'::regprocedure;
  IF v_exec IS DISTINCT FROM true OR NOT has_function_privilege(
    'nodaltra_api_runtime',
    'treasury.ingest_syncfy_bank_feed_event(text,text,text,text,text,date,date,text,jsonb)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Syncfy feed ingestion must verify provider-user ownership through a restricted function';
  END IF;

  IF has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','UPDATE')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','INSERT')
     OR has_table_privilege('nodaltra_api_runtime','accounting.journal_lines','UPDATE') THEN
    RAISE EXCEPTION 'Syncfy ingestion must not gain journal posting privileges';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='treasury'
       AND table_name IN (
         'bank_feed_provider_users',
         'bank_feed_provider_credentials',
         'bank_feed_provider_accounts'
       )
       AND column_name IN (
         'bank_username','bank_password','access_token','refresh_token',
         'session_token','api_key','secret_key','full_account_number'
       )
  ) THEN
    RAISE EXCEPTION 'Syncfy credential or full account data must never be stored in provider tables';
  END IF;

  RAISE NOTICE 'Syncfy tenant isolation, webhook queue, provider ownership and no-posting checks passed';
END $$;
