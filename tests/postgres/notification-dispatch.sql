\set ON_ERROR_STOP on

-- Synthetic fixtures: one client, one accountant, one overdue request and one submitted item.
INSERT INTO tenancy.organizations(id,legal_name,slug,status)
VALUES ('cccccccc-cccc-4ccc-8ccc-cccccccccc01','Notification Test Org','notification-test-org','active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO tenancy.legal_entities
 (id,organization_id,legal_name,rfc,entity_type,accounting_framework,status,effective_from)
VALUES
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc02','cccccccc-cccc-4ccc-8ccc-cccccccccc01',
  'Notification Test Entity','NTF010101AAA','company','NIF','active','2024-01-01')
ON CONFLICT (id) DO NOTHING;

INSERT INTO identity.users(id,email,display_name,auth_subject,status)
VALUES
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc03','notification-client@example.invalid','Notification Client','notification-test-client','active'),
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc04','notification-accountant@example.invalid','Notification Accountant','notification-test-accountant','active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO identity.memberships(id,organization_id,user_id,role_key,scopes,status)
VALUES
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc05','cccccccc-cccc-4ccc-8ccc-cccccccccc01',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc03','client_portal',
  jsonb_build_object('legalEntityIds',jsonb_build_array('cccccccc-cccc-4ccc-8ccc-cccccccccc02')),'active'),
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc06','cccccccc-cccc-4ccc-8ccc-cccccccccc01',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc04','accountant','{}'::jsonb,'active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO practice.client_access_invitations
 (id,organization_id,legal_entity_id,email,token_hash,status,expires_at,created_by,accepted_by_user_id,accepted_at)
VALUES
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc07','cccccccc-cccc-4ccc-8ccc-cccccccccc01',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc02','notification-client@example.invalid',repeat('a',64),'accepted',
  now()+interval '7 days','cccccccc-cccc-4ccc-8ccc-cccccccccc04',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc03',now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO practice.client_request_tasks
 (id,organization_id,invitation_id,legal_entity_id,task_key,title,description,document_type,
  assigned_client_user_id,status,due_at,submitted_at,created_by)
VALUES
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc08','cccccccc-cccc-4ccc-8ccc-cccccccccc01',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc07','cccccccc-cccc-4ccc-8ccc-cccccccccc02',
  'overdue_tax_certificate','Constancia fiscal','Entrega la constancia fiscal vigente.','other',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc03','requested',now()-interval '8 days',NULL,
  'cccccccc-cccc-4ccc-8ccc-cccccccccc04'),
 ('cccccccc-cccc-4ccc-8ccc-cccccccccc09','cccccccc-cccc-4ccc-8ccc-cccccccccc01',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc07','cccccccc-cccc-4ccc-8ccc-cccccccccc02',
  'submitted_invoice','Factura recibida','Factura enviada para revisión.','invoice',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc03','submitted',NULL,now()-interval '8 days',
  'cccccccc-cccc-4ccc-8ccc-cccccccccc04')
ON CONFLICT (id) DO NOTHING;

DO $$
DECLARE
  v_login boolean;
  v_super boolean;
  v_bypass boolean;
  v_force_rls boolean;
  v_owner text;
BEGIN
  SELECT rolcanlogin,rolsuper,rolbypassrls
    INTO v_login,v_super,v_bypass
    FROM pg_roles WHERE rolname='nodaltra_worker_runtime';
  IF COALESCE(v_login,true) OR COALESCE(v_super,true) OR COALESCE(v_bypass,true) THEN
    RAISE EXCEPTION 'Notification worker must remain NOLOGIN, NOSUPERUSER and NOBYPASSRLS';
  END IF;

  SELECT c.relforcerowsecurity
    INTO v_force_rls
    FROM pg_class c
   WHERE c.oid='practice.in_app_notifications'::regclass;
  IF NOT v_force_rls THEN
    RAISE EXCEPTION 'In-app notification rows must FORCE ROW LEVEL SECURITY';
  END IF;

  SELECT pg_get_userbyid(p.proowner)
    INTO v_owner
    FROM pg_proc p
   WHERE p.oid='platform.dispatch_due_client_notifications(integer)'::regprocedure;
  IF v_owner <> 'nodaltra_worker_runtime' THEN
    RAISE EXCEPTION 'Notification dispatcher must be owned by nodaltra_worker_runtime, got %',v_owner;
  END IF;

  IF NOT has_function_privilege(
    'nodaltra_api_runtime','platform.dispatch_due_client_notifications(integer)','EXECUTE'
  ) THEN
    RAISE EXCEPTION 'API runtime cannot invoke the scheduled notification dispatcher';
  END IF;
  IF NOT has_table_privilege('nodaltra_worker_runtime','practice.in_app_notifications','SELECT')
     OR NOT has_table_privilege('nodaltra_worker_runtime','practice.in_app_notifications','INSERT') THEN
    RAISE EXCEPTION 'Notification worker requires SELECT for dedupe and INSERT for dispatch';
  END IF;
  IF has_table_privilege('nodaltra_api_runtime','practice.in_app_notifications','INSERT') THEN
    RAISE EXCEPTION 'API runtime must not insert notifications directly';
  END IF;
  IF has_column_privilege('nodaltra_api_runtime','practice.in_app_notifications','title','UPDATE') THEN
    RAISE EXCEPTION 'API runtime must only update the read_at field on notifications';
  END IF;
END $$;

BEGIN;
SET LOCAL ROLE nodaltra_api_runtime;

DO $$
DECLARE
  v_result record;
  v_second record;
BEGIN
  SELECT * INTO v_result
    FROM platform.dispatch_due_client_notifications(100);
  IF v_result.client_notifications_created <> 3
     OR v_result.staff_escalations_created <> 3
     OR v_result.review_reminders_created <> 3 THEN
    RAISE EXCEPTION 'Unexpected dispatch result: client %, staff %, review %',
      v_result.client_notifications_created,
      v_result.staff_escalations_created,
      v_result.review_reminders_created;
  END IF;

  SELECT * INTO v_second
    FROM platform.dispatch_due_client_notifications(100);
  IF v_second.client_notifications_created <> 0
     OR v_second.staff_escalations_created <> 0
     OR v_second.review_reminders_created <> 0 THEN
    RAISE EXCEPTION 'Notification dispatch is not idempotent: client %, staff %, review %',
      v_second.client_notifications_created,
      v_second.staff_escalations_created,
      v_second.review_reminders_created;
  END IF;
END $$;

SELECT * FROM platform.establish_request_context(
  'cccccccc-cccc-4ccc-8ccc-cccccccccc01'::uuid,
  'notification-test-client'
);

DO $$
DECLARE v_count integer; v_read integer;
BEGIN
  SELECT count(*) INTO v_count FROM practice.in_app_notifications;
  IF v_count <> 3 THEN
    RAISE EXCEPTION 'Client should see only its three overdue reminders, found %',v_count;
  END IF;
  IF EXISTS (
    SELECT 1 FROM practice.in_app_notifications
     WHERE recipient_user_id='cccccccc-cccc-4ccc-8ccc-cccccccccc04'::uuid
  ) THEN
    RAISE EXCEPTION 'Client can see accountant notifications';
  END IF;

  UPDATE practice.in_app_notifications
     SET read_at=now()
   WHERE notification_type='client_overdue_1d'
     AND recipient_user_id=platform.current_user_id();
  GET DIAGNOSTICS v_read = ROW_COUNT;
  IF v_read <> 1 THEN RAISE EXCEPTION 'Client must be able to mark its own notification read'; END IF;

  BEGIN
    INSERT INTO practice.in_app_notifications
      (organization_id,recipient_user_id,notification_type,title,body,resource_id,dedupe_key)
    VALUES
      ('cccccccc-cccc-4ccc-8ccc-cccccccccc01',
       'cccccccc-cccc-4ccc-8ccc-cccccccccc03',
       'client_due_soon','Forged','Client must not self-create alerts.',
       'cccccccc-cccc-4ccc-8ccc-cccccccccc08','forged-client-notification');
    RAISE EXCEPTION 'Client API runtime was able to insert its own notification';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;

RESET ROLE;
SET LOCAL ROLE nodaltra_api_runtime;
SELECT * FROM platform.establish_request_context(
  'cccccccc-cccc-4ccc-8ccc-cccccccccc01'::uuid,
  'notification-test-accountant'
);

DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM practice.in_app_notifications;
  IF v_count <> 6 THEN
    RAISE EXCEPTION 'Accountant should see three overdue escalations and three review reminders, found %',v_count;
  END IF;
  IF EXISTS (
    SELECT 1 FROM practice.in_app_notifications
     WHERE recipient_user_id='cccccccc-cccc-4ccc-8ccc-cccccccccc03'::uuid
  ) THEN
    RAISE EXCEPTION 'Accountant can see client notification rows';
  END IF;
  IF platform.has_permission('notification.read_own') IS DISTINCT FROM true
     OR platform.has_permission('notification.update_own') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Accountant is missing own-notification permissions';
  END IF;
END $$;

ROLLBACK;

SELECT 'notification dispatch, escalation, idempotency and recipient RLS checks passed' AS result;
