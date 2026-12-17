-- NODALTRA Accounting OS — M06 Security, Identity Context & Runtime Foundation
-- Fail-closed runtime identity, explicit permissions, idempotent intake, and append-only assurance.
BEGIN;

CREATE SCHEMA IF NOT EXISTS security;
CREATE SCHEMA IF NOT EXISTS assurance;

DO $$
BEGIN
  CREATE ROLE nodaltra_schema_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$
BEGIN
  CREATE ROLE nodaltra_migrator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$
BEGIN
  CREATE ROLE nodaltra_api_runtime NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$
BEGIN
  CREATE ROLE nodaltra_worker_runtime NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$
BEGIN
  CREATE ROLE nodaltra_posting_executor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$
BEGIN
  CREATE ROLE nodaltra_auditor_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$
BEGIN
  CREATE ROLE nodaltra_reporting_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_identity_users_auth_subject ON identity.users(auth_subject);
CREATE UNIQUE INDEX IF NOT EXISTS uq_organizations_slug_ci ON tenancy.organizations(lower(slug));

CREATE TABLE IF NOT EXISTS security.role_permissions (
  role_key text NOT NULL,
  permission_key text NOT NULL,
  effect text NOT NULL DEFAULT 'allow' CHECK (effect IN ('allow','deny')),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(role_key,permission_key)
);

CREATE TABLE IF NOT EXISTS security.membership_permission_overrides (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  membership_id uuid NOT NULL,
  permission_key text NOT NULL,
  effect text NOT NULL CHECK (effect IN ('allow','deny')),
  reason text NOT NULL,
  expires_at timestamptz,
  created_by uuid NOT NULL REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,membership_id) REFERENCES identity.memberships(organization_id,id),
  UNIQUE (organization_id,membership_id,permission_key)
);

INSERT INTO security.role_permissions(role_key,permission_key,effect) VALUES
 ('owner','*','allow'),('admin','*','allow'),
 ('accountant','organization.read','allow'),('accountant','legal_entity.read','allow'),
 ('accountant','document.read','allow'),('accountant','document.create','allow'),
 ('accountant','document.review','allow'),('accountant','transaction.read','allow'),
 ('accountant','transaction.create','allow'),('accountant','journal.propose','allow'),
 ('accountant','decision.review','allow'),('accountant','report.read','allow'),
 ('reviewer','organization.read','allow'),('reviewer','legal_entity.read','allow'),
 ('reviewer','document.read','allow'),('reviewer','document.review','allow'),
 ('reviewer','decision.review','allow'),('reviewer','decision.approve','allow'),
 ('reviewer','journal.approve','allow'),('reviewer','report.read','allow'),
 ('contributor','organization.read','allow'),('contributor','legal_entity.read','allow'),
 ('contributor','document.create','allow'),('contributor','document.read_own','allow'),
 ('contributor','intake.submit','allow'),
 ('auditor','organization.read','allow'),('auditor','legal_entity.read','allow'),
 ('auditor','document.read','allow'),('auditor','audit.read','allow'),
 ('auditor','report.read','allow'),('auditor','assurance.read','allow'),
 ('treasury_operator','organization.read','allow'),('treasury_operator','legal_entity.read','allow'),
 ('treasury_operator','payment.prepare','allow'),('treasury_operator','payment.read','allow'),
 ('security_admin','organization.read','allow'),('security_admin','security.read','allow'),
 ('security_admin','security.manage','allow')
ON CONFLICT(role_key,permission_key) DO UPDATE SET effect=EXCLUDED.effect;

CREATE OR REPLACE FUNCTION platform.list_my_memberships(p_auth_subject text)
RETURNS TABLE (
  user_id uuid,
  organization_id uuid,
  organization_name text,
  organization_slug text,
  role_key text,
  scopes jsonb
)
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = pg_catalog, identity, tenancy
AS $$
  SELECT u.id, o.id, o.legal_name, o.slug, m.role_key, m.scopes
  FROM identity.users u
  JOIN identity.memberships m ON m.user_id = u.id
  JOIN tenancy.organizations o ON o.id = m.organization_id
  WHERE u.auth_subject = p_auth_subject
    AND u.status = 'active'
    AND m.status = 'active'
    AND o.status = 'active'
  ORDER BY o.legal_name, m.role_key
$$;

CREATE OR REPLACE FUNCTION platform.establish_request_context(
  p_organization_id uuid,
  p_auth_subject text
)
RETURNS TABLE (
  user_id uuid,
  membership_id uuid,
  role_key text,
  scopes jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, identity, tenancy, platform
AS $$
DECLARE
  v_user_id uuid;
  v_membership_id uuid;
  v_role_key text;
  v_scopes jsonb;
BEGIN
  SELECT u.id INTO v_user_id
  FROM identity.users u
  WHERE u.auth_subject = p_auth_subject AND u.status = 'active';
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authenticated subject is not mapped to an active NODALTRA user' USING ERRCODE='42501';
  END IF;

  SELECT m.id,m.role_key,m.scopes
    INTO v_membership_id,v_role_key,v_scopes
  FROM identity.memberships m
  JOIN tenancy.organizations o ON o.id=m.organization_id
  WHERE m.organization_id=p_organization_id
    AND m.user_id=v_user_id
    AND m.status='active'
    AND o.status='active';
  IF v_membership_id IS NULL THEN
    RAISE EXCEPTION 'No active membership in requested organization' USING ERRCODE='42501';
  END IF;

  PERFORM set_config('app.organization_id',p_organization_id::text,true);
  PERFORM set_config('app.user_id',v_user_id::text,true);
  RETURN QUERY SELECT v_user_id,v_membership_id,v_role_key,COALESCE(v_scopes,'{}'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION platform.has_permission(p_permission_key text)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = pg_catalog, identity, security, platform
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM identity.memberships m
    JOIN identity.users u ON u.id=m.user_id
    WHERE m.organization_id=platform.current_organization_id()
      AND m.user_id=platform.current_user_id()
      AND m.status='active'
      AND u.status='active'
      AND (
        EXISTS (
          SELECT 1 FROM security.role_permissions rp
          WHERE rp.role_key=m.role_key
            AND rp.effect='allow'
            AND (rp.permission_key=p_permission_key OR rp.permission_key='*')
        )
        OR EXISTS (
          SELECT 1 FROM security.membership_permission_overrides po
          WHERE po.organization_id=m.organization_id
            AND po.membership_id=m.id
            AND po.permission_key=p_permission_key
            AND po.effect='allow'
            AND (po.expires_at IS NULL OR po.expires_at>now())
        )
      )
      AND NOT EXISTS (
        SELECT 1 FROM security.membership_permission_overrides po
        WHERE po.organization_id=m.organization_id
          AND po.membership_id=m.id
          AND po.permission_key=p_permission_key
          AND po.effect='deny'
          AND (po.expires_at IS NULL OR po.expires_at>now())
      )
  )
$$;

CREATE TABLE IF NOT EXISTS security.idempotency_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  actor_user_id uuid NOT NULL REFERENCES identity.users(id),
  scope_key text NOT NULL,
  idempotency_key text NOT NULL,
  request_hash char(64) NOT NULL,
  resource_type text,
  resource_id uuid,
  response_status integer,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,
  UNIQUE (organization_id,scope_key,idempotency_key)
);

CREATE TABLE IF NOT EXISTS security.events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid,
  actor_type text NOT NULL CHECK(actor_type IN ('user','service','system','vendor')),
  actor_id text,
  event_type text NOT NULL,
  severity text NOT NULL CHECK(severity IN ('INFO','LOW','MEDIUM','HIGH','CRITICAL')),
  outcome text NOT NULL CHECK(outcome IN ('SUCCESS','DENIED','FAILED','PENDING')),
  object_ref text,
  reason_code text,
  trace_id uuid NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT now(),
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE IF NOT EXISTS assurance.claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  claim_key text NOT NULL,
  claim_text text NOT NULL,
  scope jsonb NOT NULL,
  status text NOT NULL CHECK(status IN ('DRAFT','SUPPORTED','SUSPENDED','EXPIRED','REJECTED')),
  owner_user_id uuid REFERENCES identity.users(id),
  reviewer_user_id uuid REFERENCES identity.users(id),
  valid_from timestamptz,
  valid_to timestamptz,
  review_due_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(organization_id,claim_key),
  UNIQUE(organization_id,id)
);

CREATE TABLE IF NOT EXISTS assurance.evidence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  claim_id uuid,
  evidence_type text NOT NULL,
  artifact_ref text NOT NULL,
  artifact_hash char(64) NOT NULL,
  artifact_version text NOT NULL,
  environment text NOT NULL CHECK(environment IN ('LOCAL','CI','DEV','STAGING','PILOT','PRODUCTION')),
  result text NOT NULL CHECK(result IN ('PASS','FAIL','BLOCKED','WARN')),
  executed_at timestamptz NOT NULL,
  limitations jsonb NOT NULL DEFAULT '[]'::jsonb,
  collected_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,claim_id) REFERENCES assurance.claims(organization_id,id)
);

CREATE TABLE IF NOT EXISTS assurance.control_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  control_id text NOT NULL,
  scope_ref text NOT NULL,
  result text NOT NULL CHECK(result IN ('PASS','FAIL','BLOCKED','WARN','UNKNOWN')),
  build_ref text,
  policy_version text,
  evidence_ref text,
  executed_at timestamptz NOT NULL DEFAULT now(),
  executed_by text NOT NULL
);

CREATE OR REPLACE FUNCTION audit.prevent_audit_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'Audit events are append-only; create a compensating event instead of mutating history'
    USING ERRCODE='55000';
END;
$$;
DROP TRIGGER IF EXISTS trg_audit_events_immutable ON audit.audit_events;
CREATE TRIGGER trg_audit_events_immutable
BEFORE UPDATE OR DELETE ON audit.audit_events
FOR EACH ROW EXECUTE FUNCTION audit.prevent_audit_event_mutation();

-- Security events and assurance artifacts are tenant-isolated.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['idempotency_records','claims','evidence','control_runs'] LOOP
    IF t='idempotency_records' THEN
      ALTER TABLE security.idempotency_records ENABLE ROW LEVEL SECURITY;
      ALTER TABLE security.idempotency_records FORCE ROW LEVEL SECURITY;
      CREATE POLICY tenant_idempotency_records ON security.idempotency_records
        USING (organization_id=platform.current_organization_id())
        WITH CHECK (organization_id=platform.current_organization_id());
    ELSIF t='claims' THEN
      ALTER TABLE assurance.claims ENABLE ROW LEVEL SECURITY;
      ALTER TABLE assurance.claims FORCE ROW LEVEL SECURITY;
      CREATE POLICY tenant_assurance_claims ON assurance.claims
        USING (organization_id=platform.current_organization_id())
        WITH CHECK (organization_id=platform.current_organization_id());
    ELSIF t='evidence' THEN
      ALTER TABLE assurance.evidence ENABLE ROW LEVEL SECURITY;
      ALTER TABLE assurance.evidence FORCE ROW LEVEL SECURITY;
      CREATE POLICY tenant_assurance_evidence ON assurance.evidence
        USING (organization_id=platform.current_organization_id())
        WITH CHECK (organization_id=platform.current_organization_id());
    ELSE
      ALTER TABLE assurance.control_runs ENABLE ROW LEVEL SECURITY;
      ALTER TABLE assurance.control_runs FORCE ROW LEVEL SECURITY;
      CREATE POLICY tenant_assurance_control_runs ON assurance.control_runs
        USING (organization_id=platform.current_organization_id())
        WITH CHECK (organization_id=platform.current_organization_id());
    END IF;
  END LOOP;
END $$;

ALTER TABLE security.events ENABLE ROW LEVEL SECURITY;
ALTER TABLE security.events FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_security_events ON security.events
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

-- The organization table is tenant-visible only after the request context is established.
ALTER TABLE tenancy.organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE tenancy.organizations FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_organizations ON tenancy.organizations;
CREATE POLICY tenant_organizations ON tenancy.organizations
  USING (id=platform.current_organization_id())
  WITH CHECK (id=platform.current_organization_id());

CREATE INDEX IF NOT EXISTS ix_memberships_user_status ON identity.memberships(user_id,status);
CREATE INDEX IF NOT EXISTS ix_idempotency_expiry ON security.idempotency_records(expires_at);
CREATE INDEX IF NOT EXISTS ix_security_events_org_time ON security.events(organization_id,occurred_at DESC);
CREATE INDEX IF NOT EXISTS ix_assurance_evidence_claim ON assurance.evidence(organization_id,claim_id,executed_at DESC);

-- Explicit grants for the API role; no posting, payment release, or tax filing DML.
GRANT USAGE ON SCHEMA platform,identity,tenancy,documents,security,assurance,audit,integrations,config TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION platform.list_my_memberships(text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION platform.establish_request_context(uuid,text) TO nodaltra_api_runtime;
GRANT EXECUTE ON FUNCTION platform.has_permission(text) TO nodaltra_api_runtime;
GRANT SELECT ON tenancy.organizations,tenancy.legal_entities TO nodaltra_api_runtime;
GRANT SELECT ON identity.users,identity.memberships TO nodaltra_api_runtime;
GRANT SELECT,INSERT ON documents.documents TO nodaltra_api_runtime;
GRANT SELECT,INSERT ON security.idempotency_records TO nodaltra_api_runtime;
GRANT INSERT ON security.events,audit.audit_events,integrations.outbox_events TO nodaltra_api_runtime;
GRANT SELECT ON assurance.claims,assurance.evidence,assurance.control_runs TO nodaltra_api_runtime;
GRANT USAGE ON SCHEMA platform,identity,tenancy,documents,security,assurance,audit TO nodaltra_auditor_readonly;
GRANT EXECUTE ON FUNCTION platform.list_my_memberships(text),platform.establish_request_context(uuid,text),platform.has_permission(text) TO nodaltra_auditor_readonly;
GRANT SELECT ON tenancy.organizations,tenancy.legal_entities,documents.documents,audit.audit_events,assurance.claims,assurance.evidence,assurance.control_runs TO nodaltra_auditor_readonly;
GRANT USAGE ON SCHEMA accounting,platform TO nodaltra_posting_executor;
GRANT EXECUTE ON FUNCTION accounting.approve_journal_entry(uuid,uuid,uuid) TO nodaltra_posting_executor;
GRANT EXECUTE ON FUNCTION accounting.post_journal_entry(uuid,uuid,uuid) TO nodaltra_posting_executor;

REVOKE ALL ON FUNCTION platform.list_my_memberships(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION platform.establish_request_context(uuid,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION platform.has_permission(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION audit.prevent_audit_event_mutation() FROM PUBLIC;

COMMIT;
