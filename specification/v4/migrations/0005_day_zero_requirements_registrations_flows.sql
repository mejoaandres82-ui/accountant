-- NODALTRA Accounting OS — M28 day-zero applicability, registrations and business flow maps
-- Execute after migrations 0001-0004 in PostgreSQL staging; do not apply directly to production.
BEGIN;
CREATE TABLE IF NOT EXISTS onboarding.onboarding_requirements (
 id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
 organization_id uuid NOT NULL,
 onboarding_case_id uuid NOT NULL,
 requirement_key text NOT NULL,
 requirement_domain text NOT NULL,
 title text NOT NULL,
 applicability_status text NOT NULL CHECK (applicability_status IN ('required','conditional','not_applicable','unknown')),
 status text NOT NULL CHECK (status IN ('open','requested','submitted','validating','verified','blocked','waived_with_approval')),
 is_blocking boolean NOT NULL DEFAULT true,
 owner_user_id uuid,
 owner_role text,
 due_at date,
 source_authority_ref text,
 source_rule_version_id uuid,
 required_evidence_types jsonb NOT NULL DEFAULT '[]'::jsonb,
 evidence_refs jsonb NOT NULL DEFAULT '[]'::jsonb,
 not_applicable_reason text,
 verified_by uuid,
 verified_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT uq_onboarding_requirements_org_id UNIQUE (organization_id,id),
 CONSTRAINT uq_onboarding_requirement_key UNIQUE (organization_id,onboarding_case_id,requirement_key),
 CONSTRAINT fk_onboarding_requirement_case FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
 CONSTRAINT ck_onboarding_requirement_na CHECK (applicability_status <> 'not_applicable' OR length(coalesce(not_applicable_reason,'')) > 5),
 CONSTRAINT ck_onboarding_requirement_verified CHECK (status <> 'verified' OR (verified_by IS NOT NULL AND verified_at IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS onboarding.external_registrations (
 id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
 organization_id uuid NOT NULL,
 legal_entity_id uuid NOT NULL,
 onboarding_case_id uuid,
 registration_type text NOT NULL CHECK (registration_type IN ('rfc','efirma','csd','imss_employer','infonavit','state_payroll_tax','municipal_license','sector_permit','bank_account','payment_processor','commercial_registry','other')),
 jurisdiction_code text NOT NULL,
 authority_name text,
 external_reference text,
 status text NOT NULL CHECK (status IN ('not_started','in_progress','active','expired','suspended','not_applicable','review')),
 effective_from date,
 expires_at date,
 renewal_due_at date,
 public_certificate_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
 secure_vault_reference text,
 source_document_id uuid,
 verified_by uuid,
 verified_at timestamptz,
 responsible_user_id uuid,
 metadata_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT uq_external_registrations_org_id UNIQUE (organization_id,id),
 CONSTRAINT uq_external_registration_ref UNIQUE (organization_id,legal_entity_id,registration_type,jurisdiction_code,external_reference),
 CONSTRAINT fk_external_registration_case FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
 CONSTRAINT fk_external_registration_entity FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
 CONSTRAINT fk_external_registration_doc FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id),
 CONSTRAINT ck_external_registration_dates CHECK (expires_at IS NULL OR effective_from IS NULL OR expires_at >= effective_from),
 CONSTRAINT ck_external_registration_active CHECK (status <> 'active' OR (effective_from IS NOT NULL AND verified_at IS NOT NULL AND verified_by IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS onboarding.business_flow_mappings (
 id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
 organization_id uuid NOT NULL,
 legal_entity_id uuid NOT NULL,
 onboarding_case_id uuid,
 flow_code text NOT NULL CHECK (flow_code IN ('revenue','sales_invoice','customer_receipt','procurement','vendor_invoice','vendor_payment','expense','payroll','inventory','production','fixed_asset','financing','refund','tax','bank_fee','payment_processor')),
 source_system text NOT NULL,
 source_channel text NOT NULL,
 target_module text NOT NULL,
 target_subledger text,
 target_account_id uuid,
 idempotency_namespace text NOT NULL,
 event_mapping jsonb NOT NULL,
 dimension_mapping jsonb NOT NULL DEFAULT '{}'::jsonb,
 required_documents jsonb NOT NULL DEFAULT '[]'::jsonb,
 control_totals_schema jsonb NOT NULL DEFAULT '{}'::jsonb,
 cadence text NOT NULL,
 status text NOT NULL CHECK (status IN ('draft','mapped','validated','approved','active','blocked','retired')),
 effective_from date NOT NULL,
 effective_to date,
 approved_by uuid,
 created_by uuid,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT uq_business_flow_mappings_org_id UNIQUE (organization_id,id),
 CONSTRAINT uq_business_flow_source UNIQUE (organization_id,legal_entity_id,flow_code,source_system,source_channel,effective_from),
 CONSTRAINT fk_business_flow_case FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
 CONSTRAINT fk_business_flow_entity FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
 CONSTRAINT fk_business_flow_account FOREIGN KEY (organization_id,target_account_id) REFERENCES accounting.chart_accounts(organization_id,id),
 CONSTRAINT ck_business_flow_dates CHECK (effective_to IS NULL OR effective_to >= effective_from),
 CONSTRAINT ck_business_flow_active CHECK (status <> 'active' OR approved_by IS NOT NULL)
);
ALTER TABLE onboarding.onboarding_requirements ENABLE ROW LEVEL SECURITY;
ALTER TABLE onboarding.onboarding_requirements FORCE ROW LEVEL SECURITY;
CREATE POLICY pol_onboarding_requirements_tenant ON onboarding.onboarding_requirements USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());
ALTER TABLE onboarding.external_registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE onboarding.external_registrations FORCE ROW LEVEL SECURITY;
CREATE POLICY pol_external_registrations_tenant ON onboarding.external_registrations USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());
ALTER TABLE onboarding.business_flow_mappings ENABLE ROW LEVEL SECURITY;
ALTER TABLE onboarding.business_flow_mappings FORCE ROW LEVEL SECURITY;
CREATE POLICY pol_business_flow_mappings_tenant ON onboarding.business_flow_mappings USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());
CREATE INDEX IF NOT EXISTS ix_onboarding_requirements_case_status ON onboarding.onboarding_requirements(organization_id,onboarding_case_id,status,is_blocking);
CREATE INDEX IF NOT EXISTS ix_external_registrations_entity_status ON onboarding.external_registrations(organization_id,legal_entity_id,status,renewal_due_at);
CREATE INDEX IF NOT EXISTS ix_business_flow_entity_status ON onboarding.business_flow_mappings(organization_id,legal_entity_id,status,flow_code);
COMMIT;