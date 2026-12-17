-- NODALTRA Accounting OS — M27 Continuous Update & Ecosystem Intelligence
-- Implementation migration: tenant-scoped update governance with platform-controlled source registry.
BEGIN;

CREATE SCHEMA IF NOT EXISTS platform_update;

CREATE TABLE IF NOT EXISTS platform_update.source_registry (
  source_id text PRIMARY KEY,
  authority text NOT NULL,
  title text NOT NULL,
  category text[] NOT NULL DEFAULT '{}',
  authority_tier text NOT NULL CHECK (authority_tier IN ('A1_PRIMARY_LEGAL','A2_OFFICIAL_AUTHORITY','A3_LICENSED_STANDARD','B1_VENDOR','B2_SECURITY_ADVISORY','C_SECONDARY_SIGNAL','I_INTERNAL_POLICY')),
  jurisdiction text NOT NULL,
  scope_tags jsonb NOT NULL DEFAULT '{}'::jsonb,
  canonical_url text NOT NULL,
  retrieval_method text NOT NULL,
  polling_cadence text NOT NULL,
  freshness_slo_hours integer NOT NULL CHECK (freshness_slo_hours > 0),
  license_status text NOT NULL,
  terms_reference text,
  status text NOT NULL CHECK (status IN ('active','paused','deprecated')),
  owner_role text NOT NULL,
  parser_key text,
  last_success_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS platform_update.source_observations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_id text NOT NULL REFERENCES platform_update.source_registry(source_id),
  external_id text,
  canonical_url text NOT NULL,
  observed_at timestamptz NOT NULL,
  published_at timestamptz,
  announced_at timestamptz,
  effective_from date,
  effective_to date,
  publication_status text NOT NULL CHECK (publication_status IN ('DRAFT','ANTICIPATED','PUBLISHED','EFFECTIVE','REPEALED','WITHDRAWN','UNKNOWN')),
  content_hash char(64) NOT NULL,
  etag text,
  content_type text,
  artifact_ref text,
  parsed_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  parser_version text NOT NULL,
  verification_status text NOT NULL CHECK (verification_status IN ('unverified','verified','rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_update_observation_source_hash UNIQUE (source_id, content_hash),
  CONSTRAINT ck_update_observation_dates CHECK (effective_to IS NULL OR effective_from IS NULL OR effective_to >= effective_from)
);

CREATE TABLE IF NOT EXISTS platform_update.source_health (
  source_id text PRIMARY KEY REFERENCES platform_update.source_registry(source_id),
  last_attempt_at timestamptz,
  last_success_at timestamptz,
  last_change_at timestamptz,
  health_status text NOT NULL CHECK (health_status IN ('fresh','aging','stale','unavailable','not_covered')),
  consecutive_failures integer NOT NULL DEFAULT 0 CHECK (consecutive_failures >= 0),
  last_http_status integer,
  last_error_code text,
  last_error_summary text,
  computed_staleness_hours numeric(12,2),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS platform_update.change_catalog (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_observation_id uuid REFERENCES platform_update.source_observations(id),
  change_key text NOT NULL UNIQUE,
  change_category text NOT NULL,
  change_kind text NOT NULL,
  summary text NOT NULL,
  diff_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  authority_state text NOT NULL CHECK (authority_state IN ('unverified','anticipated','published','effective','repealed')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS platform_update.component_registry (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  component_key text NOT NULL UNIQUE,
  component_type text NOT NULL,
  ecosystem text NOT NULL,
  current_version text,
  approved_version text,
  latest_observed_version text,
  criticality text NOT NULL CHECK (criticality IN ('low','medium','high','critical')),
  repository_or_vendor_url text,
  owner_role text NOT NULL,
  sbom_ref text,
  status text NOT NULL CHECK (status IN ('active','retiring','retired')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS platform_update.coverage_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  profile_key text NOT NULL,
  jurisdictions jsonb NOT NULL DEFAULT '[]'::jsonb,
  industries jsonb NOT NULL DEFAULT '[]'::jsonb,
  tax_regimes jsonb NOT NULL DEFAULT '[]'::jsonb,
  accounting_frameworks jsonb NOT NULL DEFAULT '[]'::jsonb,
  workforce_profiles jsonb NOT NULL DEFAULT '[]'::jsonb,
  enabled_modules jsonb NOT NULL DEFAULT '[]'::jsonb,
  approved_sources jsonb NOT NULL DEFAULT '[]'::jsonb,
  owner_user_id uuid REFERENCES identity.users(id),
  status text NOT NULL CHECK (status IN ('draft','active','suspended')),
  version_no integer NOT NULL DEFAULT 1 CHECK (version_no > 0),
  effective_from date NOT NULL,
  effective_to date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_coverage_profile_version UNIQUE (organization_id,profile_key,version_no),
  CONSTRAINT uq_coverage_profile_org_id UNIQUE (organization_id,id),
  CONSTRAINT ck_coverage_profile_dates CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

CREATE TABLE IF NOT EXISTS platform_update.entity_coverage_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  coverage_profile_id uuid NOT NULL,
  entity_specific_overrides jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL CHECK (status IN ('active','suspended')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_entity_coverage_entity FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT fk_entity_coverage_profile FOREIGN KEY (organization_id,coverage_profile_id) REFERENCES platform_update.coverage_profiles(organization_id,id),
  CONSTRAINT uq_entity_coverage UNIQUE (organization_id,legal_entity_id)
);

CREATE TABLE IF NOT EXISTS platform_update.source_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid,
  source_id text NOT NULL REFERENCES platform_update.source_registry(source_id),
  enabled boolean NOT NULL DEFAULT true,
  cadence_override text,
  freshness_slo_override_hours integer CHECK (freshness_slo_override_hours IS NULL OR freshness_slo_override_hours > 0),
  stale_action text NOT NULL DEFAULT 'warn' CHECK (stale_action IN ('warn','review','block')),
  last_observed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_source_subscriptions_org_global ON platform_update.source_subscriptions(organization_id,source_id) WHERE legal_entity_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_source_subscriptions_org_entity ON platform_update.source_subscriptions(organization_id,legal_entity_id,source_id) WHERE legal_entity_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS platform_update.change_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  change_catalog_id uuid NOT NULL REFERENCES platform_update.change_catalog(id),
  legal_entity_id uuid,
  status text NOT NULL CHECK (status IN ('new','triage','impact_review','testing','approval','scheduled','active','closed','rejected')),
  priority text NOT NULL CHECK (priority IN ('low','medium','high','critical')),
  assigned_role text,
  assigned_user_id uuid REFERENCES identity.users(id),
  due_at timestamptz,
  resolution_summary text,
  created_at timestamptz NOT NULL DEFAULT now(),
  closed_at timestamptz,
  CONSTRAINT uq_change_cases_org_id UNIQUE (organization_id,id),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id)
);

CREATE TABLE IF NOT EXISTS platform_update.impact_assessments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  change_case_id uuid NOT NULL,
  affected_entities jsonb NOT NULL DEFAULT '[]'::jsonb,
  affected_modules jsonb NOT NULL DEFAULT '[]'::jsonb,
  affected_rules jsonb NOT NULL DEFAULT '[]'::jsonb,
  affected_parameters jsonb NOT NULL DEFAULT '[]'::jsonb,
  affected_components jsonb NOT NULL DEFAULT '[]'::jsonb,
  affected_periods jsonb NOT NULL DEFAULT '[]'::jsonb,
  affected_transactions jsonb NOT NULL DEFAULT '[]'::jsonb,
  financial_impact_estimate numeric(20,4),
  risk_level text NOT NULL CHECK (risk_level IN ('low','medium','high','critical','unknown')),
  unknowns jsonb NOT NULL DEFAULT '[]'::jsonb,
  assessed_by uuid REFERENCES identity.users(id),
  assessed_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,change_case_id) REFERENCES platform_update.change_cases(organization_id,id)
);

CREATE TABLE IF NOT EXISTS platform_update.update_packages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  change_case_id uuid NOT NULL,
  package_key text NOT NULL,
  version_no integer NOT NULL CHECK (version_no > 0),
  change_type text NOT NULL CHECK (change_type IN ('legal_rule','accounting_standard','parameter','labor','api','dependency','security','ai_model','policy','schema')),
  manifest jsonb NOT NULL,
  source_evidence_hashes jsonb NOT NULL,
  test_plan jsonb NOT NULL,
  rollback_plan jsonb NOT NULL,
  manifest_hash char(64) NOT NULL,
  signature_ref text,
  status text NOT NULL CHECK (status IN ('draft','testing','blocked','approval','approved','scheduled','deployed','rejected','rolled_back')),
  created_by uuid REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  approved_at timestamptz,
  CONSTRAINT uq_update_package_version UNIQUE (organization_id,package_key,version_no),
  CONSTRAINT uq_update_package_org_id UNIQUE (organization_id,id),
  FOREIGN KEY (organization_id,change_case_id) REFERENCES platform_update.change_cases(organization_id,id)
);

CREATE TABLE IF NOT EXISTS platform_update.update_test_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  package_id uuid NOT NULL,
  suite_key text NOT NULL,
  run_type text NOT NULL CHECK (run_type IN ('unit','regression','backtest','shadow','integration','security','performance')),
  status text NOT NULL CHECK (status IN ('passed','failed','warning','skipped')),
  tests_total integer NOT NULL CHECK (tests_total >= 0),
  tests_passed integer NOT NULL CHECK (tests_passed >= 0),
  tests_failed integer NOT NULL CHECK (tests_failed >= 0),
  report_ref text,
  result_hash char(64),
  executed_at timestamptz NOT NULL DEFAULT now(),
  CHECK (tests_passed + tests_failed <= tests_total),
  FOREIGN KEY (organization_id,package_id) REFERENCES platform_update.update_packages(organization_id,id)
);

CREATE TABLE IF NOT EXISTS platform_update.update_approvals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  package_id uuid NOT NULL,
  approver_user_id uuid NOT NULL REFERENCES identity.users(id),
  approval_role text NOT NULL,
  decision text NOT NULL CHECK (decision IN ('approved','rejected','request_changes','deferred')),
  rationale text NOT NULL,
  scope_hash char(64) NOT NULL,
  decided_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,package_id) REFERENCES platform_update.update_packages(organization_id,id)
);

CREATE TABLE IF NOT EXISTS platform_update.deployments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  package_id uuid NOT NULL,
  environment text NOT NULL CHECK (environment IN ('sandbox','staging','canary','production')),
  rollout_strategy text NOT NULL,
  rollout_percent numeric(5,2) NOT NULL DEFAULT 0 CHECK (rollout_percent BETWEEN 0 AND 100),
  effective_at timestamptz NOT NULL,
  started_at timestamptz,
  completed_at timestamptz,
  status text NOT NULL CHECK (status IN ('scheduled','running','healthy','aborted','rolled_back','failed')),
  rollback_of_deployment_id uuid,
  health_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_update_deployment_org_id UNIQUE (organization_id,id),
  FOREIGN KEY (organization_id,package_id) REFERENCES platform_update.update_packages(organization_id,id),
  FOREIGN KEY (organization_id,rollback_of_deployment_id) REFERENCES platform_update.deployments(organization_id,id)
);

CREATE TABLE IF NOT EXISTS platform_update.parameter_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid,
  parameter_key text NOT NULL,
  parameter_value jsonb NOT NULL,
  unit text,
  geographic_scope jsonb NOT NULL DEFAULT '{}'::jsonb,
  occupational_scope jsonb NOT NULL DEFAULT '{}'::jsonb,
  effective_from date NOT NULL,
  effective_to date,
  source_observation_id uuid REFERENCES platform_update.source_observations(id),
  status text NOT NULL CHECK (status IN ('staged','approved','active','rejected','expired')),
  approved_by uuid REFERENCES identity.users(id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

CREATE TABLE IF NOT EXISTS platform_update.component_pins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  component_id uuid NOT NULL REFERENCES platform_update.component_registry(id),
  environment text NOT NULL CHECK (environment IN ('sandbox','staging','canary','production')),
  pinned_version text NOT NULL,
  effective_from date NOT NULL,
  effective_to date,
  status text NOT NULL CHECK (status IN ('proposed','approved','active','retired')),
  approved_by uuid REFERENCES identity.users(id),
  manifest_hash char(64) NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

CREATE INDEX IF NOT EXISTS ix_update_observations_source_observed ON platform_update.source_observations(source_id,observed_at DESC);
CREATE INDEX IF NOT EXISTS ix_update_cases_org_status_priority ON platform_update.change_cases(organization_id,status,priority);
CREATE INDEX IF NOT EXISTS ix_update_packages_org_status ON platform_update.update_packages(organization_id,status,created_at DESC);
CREATE INDEX IF NOT EXISTS ix_update_params_key_dates ON platform_update.parameter_versions(organization_id,parameter_key,effective_from,effective_to);

DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT unnest(ARRAY[
    'coverage_profiles','entity_coverage_profiles','source_subscriptions','change_cases',
    'impact_assessments','update_packages','update_test_runs','update_approvals',
    'deployments','parameter_versions','component_pins'
  ]) AS table_name
  LOOP
    EXECUTE format('ALTER TABLE platform_update.%I ENABLE ROW LEVEL SECURITY',r.table_name);
    EXECUTE format('ALTER TABLE platform_update.%I FORCE ROW LEVEL SECURITY',r.table_name);
    EXECUTE format('CREATE POLICY %I ON platform_update.%I USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id())',
      'tenant_'||r.table_name,r.table_name);
  END LOOP;
END $$;

COMMIT;
