-- NODALTRA Accounting OS — one-link client onboarding and request checklist.
-- Invitations are one-time, short-lived capabilities. Only SHA-256 hashes are persisted.
-- Client role is least-privilege and scoped to the legal entity/entities explicitly invited.
BEGIN;

CREATE TABLE IF NOT EXISTS practice.client_access_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  email citext NOT NULL,
  token_hash char(64) NOT NULL UNIQUE CHECK (token_hash ~ '^[a-f0-9]{64}$'),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','accepted','revoked')),
  expires_at timestamptz NOT NULL,
  created_by uuid NOT NULL REFERENCES identity.users(id),
  accepted_by_user_id uuid REFERENCES identity.users(id),
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_client_access_invitations_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_client_invitation_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT ck_client_invitation_expiry CHECK (expires_at > created_at),
  CONSTRAINT ck_client_invitation_acceptance CHECK (
    (status = 'accepted' AND accepted_at IS NOT NULL AND accepted_by_user_id IS NOT NULL)
    OR (status <> 'accepted' AND accepted_at IS NULL AND accepted_by_user_id IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS ix_client_invites_org_status_expiry
  ON practice.client_access_invitations(organization_id,status,expires_at DESC);
CREATE INDEX IF NOT EXISTS ix_client_invites_email
  ON practice.client_access_invitations(lower(email::text),created_at DESC);

CREATE TABLE IF NOT EXISTS practice.client_request_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  invitation_id uuid NOT NULL,
  legal_entity_id uuid NOT NULL,
  task_key text NOT NULL,
  title text NOT NULL CHECK (length(title) BETWEEN 1 AND 180),
  description text NOT NULL CHECK (length(description) BETWEEN 1 AND 1000),
  document_type text NOT NULL CHECK (document_type IN (
    'unclassified','invoice','receipt','bank_statement','payroll_support','contract','other'
  )),
  assigned_client_user_id uuid REFERENCES identity.users(id),
  status text NOT NULL DEFAULT 'requested' CHECK (
    status IN ('requested','submitted','accepted','needs_correction','waived')
  ),
  document_reference_id uuid,
  due_at timestamptz,
  submitted_at timestamptz,
  reviewed_at timestamptz,
  reviewed_by uuid REFERENCES identity.users(id),
  response_note text CHECK (response_note IS NULL OR length(response_note) <= 1000),
  created_by uuid NOT NULL REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_client_request_tasks_org_id UNIQUE (organization_id,id),
  CONSTRAINT uq_client_request_task_template UNIQUE (organization_id,invitation_id,task_key),
  CONSTRAINT fk_client_task_invitation
    FOREIGN KEY (organization_id,invitation_id)
    REFERENCES practice.client_access_invitations(organization_id,id),
  CONSTRAINT fk_client_task_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT fk_client_task_document
    FOREIGN KEY (organization_id,document_reference_id)
    REFERENCES documents.external_references(organization_id,id)
);

CREATE INDEX IF NOT EXISTS ix_client_tasks_assigned_status_due
  ON practice.client_request_tasks(organization_id,assigned_client_user_id,status,due_at);
CREATE INDEX IF NOT EXISTS ix_client_tasks_workbench
  ON practice.client_request_tasks(organization_id,status,due_at,created_at DESC);

ALTER TABLE practice.client_access_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE practice.client_access_invitations FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_client_access_invitations ON practice.client_access_invitations;
DROP POLICY IF EXISTS client_access_invitations_select_scope ON practice.client_access_invitations;
DROP POLICY IF EXISTS client_access_invitations_insert_staff ON practice.client_access_invitations;
DROP POLICY IF EXISTS client_access_invitations_update_redemption ON practice.client_access_invitations;
DROP POLICY IF EXISTS redeem_client_access_invitation ON practice.client_access_invitations;
CREATE POLICY client_access_invitations_select_scope
  ON practice.client_access_invitations
  FOR SELECT
  USING (
    organization_id=platform.current_organization_id()
    AND (
      platform.has_permission('client.invite')
      OR platform.has_permission('client.task.manage')
      OR accepted_by_user_id=platform.current_user_id()
    )
  );
-- Invitation redemption has no membership yet. This policy allows only the row
-- whose high-entropy hash is supplied to the security-definer redemption function.
CREATE POLICY redeem_client_access_invitation
  ON practice.client_access_invitations
  FOR SELECT
  USING (token_hash=current_setting('app.client_invitation_token_hash',true));
CREATE POLICY client_access_invitations_insert_staff
  ON practice.client_access_invitations
  FOR INSERT
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND platform.has_permission('client.invite')
  );
CREATE POLICY client_access_invitations_update_redemption
  ON practice.client_access_invitations
  FOR UPDATE
  USING (
    organization_id=platform.current_organization_id()
    AND (
      platform.has_permission('client.invite')
      OR token_hash=current_setting('app.client_invitation_token_hash',true)
    )
  )
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND (
      platform.has_permission('client.invite')
      OR accepted_by_user_id=platform.current_user_id()
    )
  );

ALTER TABLE practice.client_request_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE practice.client_request_tasks FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_client_request_tasks ON practice.client_request_tasks;
DROP POLICY IF EXISTS client_request_tasks_select_scope ON practice.client_request_tasks;
DROP POLICY IF EXISTS client_request_tasks_insert_staff ON practice.client_request_tasks;
DROP POLICY IF EXISTS client_request_tasks_update_scope ON practice.client_request_tasks;
CREATE POLICY client_request_tasks_select_scope
  ON practice.client_request_tasks
  FOR SELECT
  USING (
    organization_id=platform.current_organization_id()
    AND (
      platform.has_permission('client.task.manage')
      OR assigned_client_user_id=platform.current_user_id()
    )
  );
CREATE POLICY client_request_tasks_insert_staff
  ON practice.client_request_tasks
  FOR INSERT
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND platform.has_permission('client.task.manage')
  );
CREATE POLICY client_request_tasks_update_scope
  ON practice.client_request_tasks
  FOR UPDATE
  USING (
    organization_id=platform.current_organization_id()
    AND (
      platform.has_permission('client.task.manage')
      OR assigned_client_user_id=platform.current_user_id()
      OR EXISTS (
        SELECT 1
          FROM practice.client_access_invitations i
         WHERE i.organization_id=practice.client_request_tasks.organization_id
           AND i.id=practice.client_request_tasks.invitation_id
           AND i.status='pending'
           AND i.token_hash=current_setting('app.client_invitation_token_hash',true)
      )
    )
  )
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND (
      platform.has_permission('client.task.manage')
      OR assigned_client_user_id=platform.current_user_id()
    )
  );

INSERT INTO security.role_permissions(role_key,permission_key,effect) VALUES
  ('accountant','client.invite','allow'),
  ('accountant','client.task.manage','allow'),
  ('reviewer','client.task.manage','allow'),
  ('client_portal','organization.read','allow'),
  ('client_portal','legal_entity.read_own','allow'),
  ('client_portal','document.create','allow'),
  ('client_portal','document.read_own','allow'),
  ('client_portal','client.task.read_own','allow'),
  ('client_portal','intake.submit','allow')
ON CONFLICT(role_key,permission_key) DO UPDATE SET effect=EXCLUDED.effect;

GRANT USAGE ON SCHEMA practice TO nodaltra_api_runtime;
GRANT SELECT,INSERT ON practice.client_access_invitations TO nodaltra_api_runtime;
GRANT SELECT,INSERT,UPDATE ON practice.client_request_tasks TO nodaltra_api_runtime;

CREATE OR REPLACE FUNCTION platform.accept_client_invitation(
  p_token_hash text,
  p_auth_subject text,
  p_email text,
  p_display_name text,
  p_trace_id uuid
)
RETURNS TABLE (
  organization_id uuid,
  legal_entity_id uuid,
  user_id uuid,
  organization_name text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, identity, tenancy, practice, platform
AS $$
DECLARE
  v_invite practice.client_access_invitations%ROWTYPE;
  v_user_id uuid;
  v_existing_subject text;
  v_existing_status text;
  v_organization_name text;
BEGIN
  IF p_token_hash !~ '^[a-f0-9]{64}
     OR length(p_auth_subject)>255
     OR NULLIF(trim(p_email),'') IS NULL
     OR length(p_email)>320
     OR NULLIF(trim(p_display_name),'') IS NULL
     OR length(p_display_name)>160 THEN
    RAISE EXCEPTION 'Invalid invitation redemption input' USING ERRCODE='22023';
  END IF;

  PERFORM set_config('app.client_invitation_token_hash',p_token_hash,true);
  SELECT * INTO v_invite
    FROM practice.client_access_invitations i
   WHERE i.token_hash=p_token_hash
   FOR UPDATE;

  IF NOT FOUND
     OR v_invite.status = 'revoked'
     OR lower(v_invite.email::text) <> lower(trim(p_email)) THEN
    RAISE EXCEPTION 'Invitation is invalid, revoked, or belongs to another email'
      USING ERRCODE='42501';
  END IF;

  -- Idempotent retry: a response may be lost after the one-time redemption committed.
  -- Only the same active OIDC identity may replay the already accepted invitation.
  IF v_invite.status = 'accepted' THEN
    SELECT u.id INTO v_user_id
      FROM identity.users u
     WHERE u.id=v_invite.accepted_by_user_id
       AND u.auth_subject=p_auth_subject
       AND lower(u.email::text)=lower(trim(p_email))
       AND u.status='active';
    IF v_user_id IS NULL THEN
      RAISE EXCEPTION 'Invitation was already used by another identity'
        USING ERRCODE='42501';
    END IF;
    SELECT o.legal_name INTO v_organization_name
      FROM tenancy.organizations o
     WHERE o.id=v_invite.organization_id AND o.status='active';
    IF v_organization_name IS NULL THEN
      RAISE EXCEPTION 'The invited organization is not active' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT v_invite.organization_id,v_invite.legal_entity_id,v_user_id,v_organization_name;
    RETURN;
  END IF;

  IF v_invite.status <> 'pending' OR v_invite.expires_at <= now() THEN
    RAISE EXCEPTION 'Invitation is expired or already used' USING ERRCODE='42501';
  END IF;

  SELECT o.legal_name INTO v_organization_name
    FROM tenancy.organizations o
   WHERE o.id=v_invite.organization_id AND o.status='active';
  IF v_organization_name IS NULL THEN
    RAISE EXCEPTION 'The invited organization is not active' USING ERRCODE='42501';
  END IF;

  PERFORM set_config('app.organization_id',v_invite.organization_id::text,true);

  SELECT u.id,u.auth_subject,u.status
    INTO v_user_id,v_existing_subject,v_existing_status
    FROM identity.users u
   WHERE lower(u.email::text)=lower(trim(p_email))
   ORDER BY u.created_at
   LIMIT 1
   FOR UPDATE;

  IF v_user_id IS NOT NULL THEN
    IF v_existing_status='disabled' THEN
      RAISE EXCEPTION 'Disabled identities cannot be activated by an invitation'
        USING ERRCODE='42501';
    END IF;
    IF v_existing_subject <> p_auth_subject AND v_existing_status='active' THEN
      RAISE EXCEPTION 'Email is already bound to a different active identity'
        USING ERRCODE='42501';
    END IF;
    IF EXISTS (
      SELECT 1 FROM identity.users u
       WHERE u.auth_subject=p_auth_subject AND u.id<>v_user_id
    ) THEN
      RAISE EXCEPTION 'Identity subject is already bound to another user'
        USING ERRCODE='23505';
    END IF;
    UPDATE identity.users
       SET auth_subject=p_auth_subject,display_name=trim(p_display_name),status='active'
     WHERE id=v_user_id;
  ELSE
    IF EXISTS (SELECT 1 FROM identity.users u WHERE u.auth_subject=p_auth_subject) THEN
      RAISE EXCEPTION 'Identity subject is already bound to another user'
        USING ERRCODE='23505';
    END IF;
    INSERT INTO identity.users(email,display_name,auth_subject,status)
    VALUES (lower(trim(p_email))::citext,trim(p_display_name),p_auth_subject,'active')
    RETURNING id INTO v_user_id;
  END IF;

  IF EXISTS (
    SELECT 1 FROM identity.memberships m
     WHERE m.organization_id=v_invite.organization_id
       AND m.user_id=v_user_id
       AND m.status='active'
       AND m.role_key<>'client_portal'
  ) THEN
    RAISE EXCEPTION 'An existing staff membership cannot be converted through a client invitation'
      USING ERRCODE='42501';
  END IF;

  INSERT INTO identity.memberships(organization_id,user_id,role_key,scopes,status)
  VALUES (
    v_invite.organization_id,
    v_user_id,
    'client_portal',
    jsonb_build_object('legalEntityIds',jsonb_build_array(v_invite.legal_entity_id::text)),
    'active'
  )
  ON CONFLICT (organization_id,user_id,role_key)
  DO UPDATE SET
    status='active',
    scopes=jsonb_set(
      COALESCE(identity.memberships.scopes,'{}'::jsonb),
      '{legalEntityIds}',
      COALESCE(identity.memberships.scopes->'legalEntityIds','[]'::jsonb)
        || jsonb_build_array(v_invite.legal_entity_id::text),
      true
    );

  PERFORM set_config('app.user_id',v_user_id::text,true);

  -- Assign tasks while the invitation is still pending: the token-scoped RLS
  -- policy permits this one exact redemption transaction and nothing else.
  UPDATE practice.client_request_tasks
     SET assigned_client_user_id=v_user_id,updated_at=now()
   WHERE invitation_id=v_invite.id AND organization_id=v_invite.organization_id
     AND assigned_client_user_id IS NULL;

  UPDATE practice.client_access_invitations
     SET status='accepted',accepted_by_user_id=v_user_id,accepted_at=now()
   WHERE id=v_invite.id AND organization_id=v_invite.organization_id AND status='pending';

  -- Keep membership creation, invitation consumption and event delivery intent atomic.
  INSERT INTO audit.audit_events
    (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata)
  VALUES
    (v_invite.organization_id,'user',v_user_id::text,'client.invitation_accepted',
     'client_invitation',v_invite.id,p_trace_id,
     jsonb_build_object('legalEntityId',v_invite.legal_entity_id));

  INSERT INTO integrations.outbox_events
    (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count)
  VALUES
    (v_invite.organization_id,'client_invitation',v_invite.id,'client.invitation.accepted',
     jsonb_build_object('userId',v_user_id,'legalEntityId',v_invite.legal_entity_id),now(),0);

  INSERT INTO security.events
    (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata)
  VALUES
    (v_invite.organization_id,'user',v_user_id::text,'CLIENT_INVITATION_ACCEPTED',
     'INFO','SUCCESS',v_invite.id::text,p_trace_id,
     jsonb_build_object('legalEntityId',v_invite.legal_entity_id));

  RETURN QUERY SELECT v_invite.organization_id,v_invite.legal_entity_id,v_user_id,v_organization_name;
END;
$;

GRANT EXECUTE ON FUNCTION platform.accept_client_invitation(text,text,text,text,uuid) TO nodaltra_api_runtime;
REVOKE ALL ON FUNCTION platform.accept_client_invitation(text,text,text,text,uuid) FROM PUBLIC;

COMMIT;

     OR p_trace_id IS NULL
     OR NULLIF(trim(p_auth_subject),'') IS NULL
     OR length(p_auth_subject)>255
     OR NULLIF(trim(p_email),'') IS NULL
     OR length(p_email)>320
     OR NULLIF(trim(p_display_name),'') IS NULL
     OR length(p_display_name)>160 THEN
    RAISE EXCEPTION 'Invalid invitation redemption input' USING ERRCODE='22023';
  END IF;

  PERFORM set_config('app.client_invitation_token_hash',p_token_hash,true);
  SELECT * INTO v_invite
    FROM practice.client_access_invitations i
   WHERE i.token_hash=p_token_hash
   FOR UPDATE;

  IF NOT FOUND
     OR v_invite.status <> 'pending'
     OR v_invite.expires_at <= now()
     OR v_invite.revoked_at IS NOT NULL
     OR lower(v_invite.email::text) <> lower(trim(p_email)) THEN
    RAISE EXCEPTION 'Invitation is invalid, expired, revoked, already used, or belongs to another email'
      USING ERRCODE='42501';
  END IF;

  PERFORM set_config('app.organization_id',v_invite.organization_id::text,true);

  SELECT u.id,u.auth_subject,u.status
    INTO v_user_id,v_existing_subject,v_existing_status
    FROM identity.users u
   WHERE lower(u.email::text)=lower(trim(p_email))
   ORDER BY u.created_at
   LIMIT 1
   FOR UPDATE;

  IF v_user_id IS NOT NULL THEN
    IF v_existing_subject <> p_auth_subject AND v_existing_status='active' THEN
      RAISE EXCEPTION 'Email is already bound to a different active identity'
        USING ERRCODE='42501';
    END IF;
    IF EXISTS (
      SELECT 1 FROM identity.users u
       WHERE u.auth_subject=p_auth_subject AND u.id<>v_user_id
    ) THEN
      RAISE EXCEPTION 'Identity subject is already bound to another user'
        USING ERRCODE='23505';
    END IF;
    UPDATE identity.users
       SET auth_subject=p_auth_subject,display_name=trim(p_display_name),status='active'
     WHERE id=v_user_id;
  ELSE
    IF EXISTS (SELECT 1 FROM identity.users u WHERE u.auth_subject=p_auth_subject) THEN
      RAISE EXCEPTION 'Identity subject is already bound to another user'
        USING ERRCODE='23505';
    END IF;
    INSERT INTO identity.users(email,display_name,auth_subject,status)
    VALUES (lower(trim(p_email))::citext,trim(p_display_name),p_auth_subject,'active')
    RETURNING id INTO v_user_id;
  END IF;

  IF EXISTS (
    SELECT 1 FROM identity.memberships m
     WHERE m.organization_id=v_invite.organization_id
       AND m.user_id=v_user_id
       AND m.status='active'
       AND m.role_key<>'client_portal'
  ) THEN
    RAISE EXCEPTION 'An existing staff membership cannot be converted through a client invitation'
      USING ERRCODE='42501';
  END IF;

  INSERT INTO identity.memberships(organization_id,user_id,role_key,scopes,status)
  VALUES (
    v_invite.organization_id,
    v_user_id,
    'client_portal',
    jsonb_build_object('legalEntityIds',jsonb_build_array(v_invite.legal_entity_id::text)),
    'active'
  )
  ON CONFLICT (organization_id,user_id,role_key)
  DO UPDATE SET
    status='active',
    scopes=jsonb_set(
      COALESCE(identity.memberships.scopes,'{}'::jsonb),
      '{legalEntityIds}',
      COALESCE(identity.memberships.scopes->'legalEntityIds','[]'::jsonb)
        || jsonb_build_array(v_invite.legal_entity_id::text),
      true
    );

  -- Assign tasks while the invitation is still pending; token-scoped RLS
  -- permits only this exact redemption transaction to assign them.
  UPDATE practice.client_request_tasks
     SET assigned_client_user_id=v_user_id,updated_at=now()
   WHERE invitation_id=v_invite.id AND organization_id=v_invite.organization_id
     AND assigned_client_user_id IS NULL;

  UPDATE practice.client_access_invitations
     SET status='accepted',accepted_by_user_id=v_user_id,accepted_at=now()
   WHERE id=v_invite.id AND organization_id=v_invite.organization_id AND status='pending';

  RETURN QUERY
    SELECT v_invite.organization_id,v_invite.legal_entity_id,v_user_id,o.legal_name
      FROM tenancy.organizations o
     WHERE o.id=v_invite.organization_id AND o.status='active';
END;
$$;

GRANT EXECUTE ON FUNCTION platform.accept_client_invitation(text,text,text,text,uuid) TO nodaltra_api_runtime;
REVOKE ALL ON FUNCTION platform.accept_client_invitation(text,text,text,text,uuid) FROM PUBLIC;

COMMIT;
