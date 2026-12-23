-- NODALTRA Accountant OS — in-app notification engine and recurring escalation.
-- The cron worker has no login and no BYPASSRLS. It receives one explicit SECURITY DEFINER path.

BEGIN;

CREATE TABLE IF NOT EXISTS practice.in_app_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  recipient_user_id uuid NOT NULL REFERENCES identity.users(id),
  notification_type text NOT NULL CHECK (notification_type IN (
    'client_due_soon','client_due_today','client_overdue_1d','client_overdue_3d','client_overdue_7d',
    'staff_due_today','staff_overdue_1d','staff_overdue_3d','staff_overdue_7d',
    'staff_review_pending_1d','staff_review_pending_3d','staff_review_pending_7d'
  )),
  title text NOT NULL CHECK (length(title) BETWEEN 1 AND 160),
  body text NOT NULL CHECK (length(body) BETWEEN 1 AND 1000),
  priority text NOT NULL DEFAULT 'normal' CHECK (priority IN ('low','normal','high','urgent')),
  resource_type text NOT NULL DEFAULT 'client_request_task' CHECK (resource_type='client_request_task'),
  resource_id uuid NOT NULL,
  dedupe_key text NOT NULL CHECK (length(dedupe_key) BETWEEN 1 AND 240),
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz,
  CONSTRAINT uq_in_app_notifications_dedupe UNIQUE (organization_id,recipient_user_id,dedupe_key),
  CONSTRAINT fk_in_app_notification_task
    FOREIGN KEY (organization_id,resource_id)
    REFERENCES practice.client_request_tasks(organization_id,id)
);

CREATE INDEX IF NOT EXISTS ix_in_app_notifications_inbox
  ON practice.in_app_notifications(organization_id,recipient_user_id,read_at,created_at DESC);
CREATE INDEX IF NOT EXISTS ix_in_app_notifications_unread
  ON practice.in_app_notifications(organization_id,recipient_user_id,created_at DESC)
  WHERE read_at IS NULL;

ALTER TABLE practice.in_app_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE practice.in_app_notifications FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS in_app_notifications_select_own ON practice.in_app_notifications;
DROP POLICY IF EXISTS in_app_notifications_update_own ON practice.in_app_notifications;
DROP POLICY IF EXISTS in_app_notifications_worker_insert ON practice.in_app_notifications;
DROP POLICY IF EXISTS in_app_notifications_worker_select ON practice.in_app_notifications;

CREATE POLICY in_app_notifications_select_own
  ON practice.in_app_notifications
  FOR SELECT
  USING (
    organization_id=platform.current_organization_id()
    AND recipient_user_id=platform.current_user_id()
  );

CREATE POLICY in_app_notifications_update_own
  ON practice.in_app_notifications
  FOR UPDATE
  USING (
    organization_id=platform.current_organization_id()
    AND recipient_user_id=platform.current_user_id()
  )
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND recipient_user_id=platform.current_user_id()
  );

-- Only the non-login notification worker can create cross-tenant notifications.
CREATE POLICY in_app_notifications_worker_insert
  ON practice.in_app_notifications
  FOR INSERT
  WITH CHECK (current_user='nodaltra_worker_runtime');

-- The non-login worker may read rows only to enforce idempotent ON CONFLICT checks.
CREATE POLICY in_app_notifications_worker_select
  ON practice.in_app_notifications
  FOR SELECT
  USING (current_user='nodaltra_worker_runtime');

ALTER TABLE identity.memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE identity.memberships FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS worker_read_memberships_for_notifications ON identity.memberships;
CREATE POLICY worker_read_memberships_for_notifications
  ON identity.memberships
  FOR SELECT
  USING (current_user='nodaltra_worker_runtime');

DROP POLICY IF EXISTS worker_read_client_request_tasks ON practice.client_request_tasks;
CREATE POLICY worker_read_client_request_tasks
  ON practice.client_request_tasks
  FOR SELECT
  USING (current_user='nodaltra_worker_runtime');

INSERT INTO security.role_permissions(role_key,permission_key,effect) VALUES
  ('client_portal','notification.read_own','allow'),
  ('client_portal','notification.update_own','allow'),
  ('accountant','notification.read_own','allow'),
  ('accountant','notification.update_own','allow'),
  ('reviewer','notification.read_own','allow'),
  ('reviewer','notification.update_own','allow')
ON CONFLICT(role_key,permission_key) DO UPDATE SET effect=EXCLUDED.effect;

GRANT USAGE ON SCHEMA practice,identity,security,platform TO nodaltra_worker_runtime;
GRANT SELECT ON identity.users,identity.memberships,security.role_permissions,practice.client_request_tasks,
  practice.in_app_notifications TO nodaltra_worker_runtime;
GRANT INSERT ON practice.in_app_notifications TO nodaltra_worker_runtime;
GRANT EXECUTE ON FUNCTION platform.current_organization_id(),platform.current_user_id(),platform.has_permission(text)
  TO nodaltra_worker_runtime;

GRANT USAGE ON SCHEMA practice TO nodaltra_api_runtime;
GRANT SELECT ON practice.in_app_notifications TO nodaltra_api_runtime;
GRANT UPDATE(read_at) ON practice.in_app_notifications TO nodaltra_api_runtime;

CREATE OR REPLACE FUNCTION platform.dispatch_due_client_notifications(p_limit integer DEFAULT 250)
RETURNS TABLE (
  client_notifications_created integer,
  staff_escalations_created integer,
  review_reminders_created integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, identity, security, practice, platform
AS $$
DECLARE
  v_now timestamptz := clock_timestamp();
  v_limit integer;
  v_client_count integer := 0;
  v_staff_count integer := 0;
  v_review_count integer := 0;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 1000 THEN
    RAISE EXCEPTION 'Notification batch size must be between 1 and 1000'
      USING ERRCODE='22023';
  END IF;
  v_limit := p_limit;

  WITH eligible_tasks AS MATERIALIZED (
    SELECT t.*
      FROM practice.client_request_tasks t
     WHERE t.status IN ('requested','needs_correction')
       AND t.assigned_client_user_id IS NOT NULL
       AND t.due_at IS NOT NULL
     ORDER BY t.due_at,t.created_at
     LIMIT v_limit
  ),
  stages AS (
    SELECT t.id,t.organization_id,t.assigned_client_user_id,t.title,t.status,t.due_at,
           'client_due_soon'::text AS notification_type,
           'Documento próximo a vencer'::text AS title_text,
           'Tu documento vence en las próximas 24 horas: '::text AS body_prefix,
           '.'::text AS body_suffix,'normal'::text AS priority
      FROM eligible_tasks t
     WHERE t.due_at > v_now AND t.due_at <= v_now + interval '24 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.assigned_client_user_id,t.title,t.status,t.due_at,
           'client_due_today','Documento con vencimiento de hoy',
           'La fecha límite del documento llegó hoy: ','.','high'
      FROM eligible_tasks t
     WHERE t.due_at <= v_now AND t.due_at > v_now - interval '24 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.assigned_client_user_id,t.title,t.status,t.due_at,
           'client_overdue_1d','Documento vencido',
           'Tu documento lleva al menos un día vencido: ','. Envía la referencia o contacta al despacho.','high'
      FROM eligible_tasks t
     WHERE t.due_at <= v_now - interval '24 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.assigned_client_user_id,t.title,t.status,t.due_at,
           'client_overdue_3d','Seguimiento de documento vencido',
           'Tu documento continúa pendiente después de tres días: ','. Atiende esta solicitud o contacta al despacho.','high'
      FROM eligible_tasks t
     WHERE t.due_at <= v_now - interval '72 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.assigned_client_user_id,t.title,t.status,t.due_at,
           'client_overdue_7d','Documento requiere atención',
           'Tu documento continúa pendiente después de siete días: ','. El despacho recibirá una alerta de escalamiento.','urgent'
      FROM eligible_tasks t
     WHERE t.due_at <= v_now - interval '168 hours'
  )
  INSERT INTO practice.in_app_notifications (
    organization_id,recipient_user_id,notification_type,title,body,priority,
    resource_type,resource_id,dedupe_key,metadata
  )
  SELECT s.organization_id,s.assigned_client_user_id,s.notification_type,s.title_text,
         s.body_prefix || s.title || s.body_suffix,s.priority,
         'client_request_task',s.id,
         'client:' || s.id::text || ':' || s.notification_type || ':' || extract(epoch FROM s.due_at)::bigint::text,
         jsonb_build_object('taskId',s.id,'dueAt',s.due_at,'taskStatus',s.status)
    FROM stages s
    JOIN identity.users u ON u.id=s.assigned_client_user_id AND u.status='active'
  ON CONFLICT (organization_id,recipient_user_id,dedupe_key) DO NOTHING;

  GET DIAGNOSTICS v_client_count = ROW_COUNT;

  WITH overdue_tasks AS MATERIALIZED (
    SELECT t.*
      FROM practice.client_request_tasks t
     WHERE t.status IN ('requested','needs_correction')
       AND t.due_at IS NOT NULL
       AND t.due_at <= v_now
     ORDER BY t.due_at,t.created_at
     LIMIT v_limit
  ),
  staff_stages AS (
    SELECT t.id,t.organization_id,t.title,t.status,t.due_at,
           'staff_due_today'::text AS notification_type,
           'Documento con vencimiento alcanzado'::text AS title_text,
           'Un documento del cliente requiere seguimiento hoy: '::text AS body_prefix,
           '.'::text AS body_suffix,'high'::text AS priority
      FROM overdue_tasks t
     WHERE t.due_at > v_now - interval '24 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.title,t.status,t.due_at,
           'staff_overdue_1d','Documento vencido · primer escalamiento',
           'Un documento de cliente lleva al menos un día vencido: ','.','high'
      FROM overdue_tasks t
     WHERE t.due_at <= v_now - interval '24 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.title,t.status,t.due_at,
           'staff_overdue_3d','Documento vencido · segundo escalamiento',
           'Un documento de cliente lleva al menos tres días vencido: ','. Revisa el bloqueo y contacta al cliente.','high'
      FROM overdue_tasks t
     WHERE t.due_at <= v_now - interval '72 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.title,t.status,t.due_at,
           'staff_overdue_7d','Documento vencido · escalamiento prioritario',
           'Un documento de cliente lleva al menos siete días vencido: ','. Requiere intervención del responsable del despacho.','urgent'
      FROM overdue_tasks t
     WHERE t.due_at <= v_now - interval '168 hours'
  )
  INSERT INTO practice.in_app_notifications (
    organization_id,recipient_user_id,notification_type,title,body,priority,
    resource_type,resource_id,dedupe_key,metadata
  )
  SELECT s.organization_id,m.user_id,s.notification_type,s.title_text,
         s.body_prefix || s.title || s.body_suffix,s.priority,
         'client_request_task',s.id,
         'staff:' || s.id::text || ':' || s.notification_type || ':' || extract(epoch FROM s.due_at)::bigint::text,
         jsonb_build_object('taskId',s.id,'dueAt',s.due_at,'taskStatus',s.status)
    FROM staff_stages s
    JOIN identity.memberships m
      ON m.organization_id=s.organization_id AND m.status='active'
    JOIN identity.users u ON u.id=m.user_id AND u.status='active'
   WHERE EXISTS (
     SELECT 1
       FROM security.role_permissions rp
      WHERE rp.role_key=m.role_key
        AND rp.effect='allow'
        AND rp.permission_key IN ('client.task.manage','*')
   )
  ON CONFLICT (organization_id,recipient_user_id,dedupe_key) DO NOTHING;

  GET DIAGNOSTICS v_staff_count = ROW_COUNT;

  WITH submitted_tasks AS MATERIALIZED (
    SELECT t.*
      FROM practice.client_request_tasks t
     WHERE t.status='submitted'
       AND t.submitted_at IS NOT NULL
     ORDER BY t.submitted_at,t.created_at
     LIMIT v_limit
  ),
  review_stages AS (
    SELECT t.id,t.organization_id,t.title,t.status,t.submitted_at,
           'staff_review_pending_1d'::text AS notification_type,
           'Documento pendiente de revisión'::text AS title_text,
           'Una entrega lleva al menos un día esperando revisión: '::text AS body_prefix,
           '.'::text AS body_suffix,'normal'::text AS priority
      FROM submitted_tasks t
     WHERE t.submitted_at <= v_now - interval '24 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.title,t.status,t.submitted_at,
           'staff_review_pending_3d','Revisión documental atrasada',
           'Una entrega lleva al menos tres días esperando revisión: ','.','high'
      FROM submitted_tasks t
     WHERE t.submitted_at <= v_now - interval '72 hours'
    UNION ALL
    SELECT t.id,t.organization_id,t.title,t.status,t.submitted_at,
           'staff_review_pending_7d','Revisión documental requiere escalamiento',
           'Una entrega lleva al menos siete días esperando revisión: ','. Asigna un revisor o resuelve la excepción.','urgent'
      FROM submitted_tasks t
     WHERE t.submitted_at <= v_now - interval '168 hours'
  )
  INSERT INTO practice.in_app_notifications (
    organization_id,recipient_user_id,notification_type,title,body,priority,
    resource_type,resource_id,dedupe_key,metadata
  )
  SELECT s.organization_id,m.user_id,s.notification_type,s.title_text,
         s.body_prefix || s.title || s.body_suffix,s.priority,
         'client_request_task',s.id,
         'review:' || s.id::text || ':' || s.notification_type || ':' || extract(epoch FROM s.submitted_at)::bigint::text,
         jsonb_build_object('taskId',s.id,'submittedAt',s.submitted_at,'taskStatus',s.status)
    FROM review_stages s
    JOIN identity.memberships m
      ON m.organization_id=s.organization_id AND m.status='active'
    JOIN identity.users u ON u.id=m.user_id AND u.status='active'
   WHERE EXISTS (
     SELECT 1
       FROM security.role_permissions rp
      WHERE rp.role_key=m.role_key
        AND rp.effect='allow'
        AND rp.permission_key IN ('client.task.manage','*')
   )
  ON CONFLICT (organization_id,recipient_user_id,dedupe_key) DO NOTHING;

  GET DIAGNOSTICS v_review_count = ROW_COUNT;

  RETURN QUERY SELECT v_client_count,v_staff_count,v_review_count;
END;
$$;

-- The migration identity inherits this non-login role only to assign the SECURITY DEFINER owner.
GRANT nodaltra_worker_runtime TO nodaltra_migrator;
GRANT CREATE ON SCHEMA platform TO nodaltra_worker_runtime;
ALTER FUNCTION platform.dispatch_due_client_notifications(integer) OWNER TO nodaltra_worker_runtime;
REVOKE CREATE ON SCHEMA platform FROM nodaltra_worker_runtime;
REVOKE ALL ON FUNCTION platform.dispatch_due_client_notifications(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION platform.dispatch_due_client_notifications(integer) TO nodaltra_api_runtime;

COMMIT;
