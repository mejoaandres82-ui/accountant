-- NODALTRA Accounting OS — M28 Business Lifecycle & Accounting Initialization
-- Implementation migration: Day Zero structures. All monetary amounts use NUMERIC.
BEGIN;

CREATE SCHEMA IF NOT EXISTS onboarding;

CREATE TABLE IF NOT EXISTS onboarding.onboarding_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  case_number text NOT NULL,
  case_type text NOT NULL CHECK (case_type IN ('greenfield','existing_business_migration','accountant_transition','fiscal_year_cutover','multi_entity_addition')),
  business_start_date date NOT NULL,
  accounting_cutover_date date NOT NULL,
  fiscal_year_start_month smallint NOT NULL CHECK (fiscal_year_start_month BETWEEN 1 AND 12),
  accounting_framework text NOT NULL,
  tax_profile_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  business_profile_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  source_system text,
  status text NOT NULL CHECK (status IN ('draft','collecting','validating','ready_for_review','approved','active','blocked','rejected','cancelled')),
  owner_user_id uuid REFERENCES identity.users(id),
  opened_by uuid REFERENCES identity.users(id),
  approved_by uuid REFERENCES identity.users(id),
  approved_at timestamptz,
  activated_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_onboarding_cases_org_id UNIQUE (organization_id,id),
  CONSTRAINT uq_onboarding_cases_number UNIQUE (organization_id,case_number),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  CHECK (accounting_cutover_date >= business_start_date OR case_type <> 'greenfield')
);

CREATE TABLE IF NOT EXISTS onboarding.accounting_books (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid,
  book_code text NOT NULL CHECK (book_code IN ('financial','tax','management','budget','government','statutory')),
  accounting_framework text NOT NULL,
  accounting_basis text NOT NULL CHECK (accounting_basis IN ('accrual','cash','modified_accrual','regulatory','management')),
  currency_code char(3) NOT NULL,
  effective_from date NOT NULL,
  effective_to date,
  status text NOT NULL CHECK (status IN ('draft','approved','active','retired')),
  policy_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  approved_by uuid REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_accounting_books_org_id UNIQUE (organization_id,id),
  CONSTRAINT uq_accounting_books_entity_code UNIQUE (organization_id,legal_entity_id,book_code,effective_from),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

CREATE TABLE IF NOT EXISTS onboarding.chart_account_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  onboarding_case_id uuid NOT NULL,
  source_system text NOT NULL,
  source_account_code text NOT NULL,
  source_account_name text NOT NULL,
  target_account_id uuid,
  mapping_type text NOT NULL CHECK (mapping_type IN ('one_to_one','many_to_one','split_rule','not_applicable')),
  mapping_rule jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL CHECK (status IN ('unmapped','proposed','approved','rejected')),
  rationale text,
  approved_by uuid REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_chart_account_mappings_org_id UNIQUE (organization_id,id),
  CONSTRAINT uq_chart_account_mappings_source UNIQUE (organization_id,onboarding_case_id,source_system,source_account_code),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,target_account_id) REFERENCES accounting.chart_accounts(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.migration_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  source_system text NOT NULL,
  source_version text,
  source_file_document_id uuid,
  source_hash char(64) NOT NULL,
  source_extracted_at timestamptz NOT NULL,
  cutover_date date NOT NULL,
  row_count bigint NOT NULL DEFAULT 0 CHECK (row_count >= 0),
  imported_count bigint NOT NULL DEFAULT 0 CHECK (imported_count >= 0),
  rejected_count bigint NOT NULL DEFAULT 0 CHECK (rejected_count >= 0),
  status text NOT NULL CHECK (status IN ('received','mapping','validating','rejected','validated','approved','posted','archived')),
  mapping_version text,
  created_by uuid REFERENCES identity.users(id),
  approved_by uuid REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_migration_batches_org_id UNIQUE (organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,source_file_document_id) REFERENCES documents.documents(organization_id,id),
  CHECK (imported_count + rejected_count <= row_count)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_balance_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  migration_batch_id uuid,
  as_of_date date NOT NULL,
  currency_code char(3) NOT NULL,
  source_trial_balance_document_id uuid,
  source_hash char(64),
  debit_total numeric(20,6) NOT NULL DEFAULT 0 CHECK (debit_total >= 0),
  credit_total numeric(20,6) NOT NULL DEFAULT 0 CHECK (credit_total >= 0),
  line_count integer NOT NULL DEFAULT 0 CHECK (line_count >= 0),
  status text NOT NULL CHECK (status IN ('draft','imported','validating','rejected','reconciled','approved','posted','superseded')),
  posted_journal_entry_id uuid,
  created_by uuid REFERENCES identity.users(id),
  approved_by uuid REFERENCES identity.users(id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_opening_balance_batches_org_id UNIQUE (organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,migration_batch_id) REFERENCES onboarding.migration_batches(organization_id,id),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,source_trial_balance_document_id) REFERENCES documents.documents(organization_id,id),
  FOREIGN KEY (organization_id,posted_journal_entry_id) REFERENCES accounting.journal_entries(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_balance_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  opening_batch_id uuid NOT NULL,
  line_number integer NOT NULL CHECK (line_number > 0),
  source_account_code text NOT NULL,
  account_id uuid NOT NULL,
  description text,
  debit numeric(20,6) NOT NULL DEFAULT 0 CHECK (debit >= 0),
  credit numeric(20,6) NOT NULL DEFAULT 0 CHECK (credit >= 0),
  currency_code char(3) NOT NULL,
  counterparty_id uuid,
  dimension_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  source_line_reference text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_opening_balance_lines_org_id UNIQUE (organization_id,id),
  CONSTRAINT uq_opening_balance_line_no UNIQUE (organization_id,opening_batch_id,line_number),
  FOREIGN KEY (organization_id,opening_batch_id) REFERENCES onboarding.opening_balance_batches(organization_id,id),
  FOREIGN KEY (organization_id,account_id) REFERENCES accounting.chart_accounts(organization_id,id),
  FOREIGN KEY (organization_id,counterparty_id) REFERENCES master.counterparties(organization_id,id),
  CHECK ((debit > 0 AND credit = 0) OR (credit > 0 AND debit = 0))
);

CREATE TABLE IF NOT EXISTS onboarding.opening_subledger_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  subledger_type text NOT NULL CHECK (subledger_type IN ('accounts_receivable','accounts_payable')),
  counterparty_id uuid NOT NULL,
  source_document_id uuid,
  external_item_reference text NOT NULL,
  issued_on date NOT NULL,
  due_on date,
  currency_code char(3) NOT NULL,
  original_amount numeric(20,6) NOT NULL CHECK (original_amount >= 0),
  outstanding_amount numeric(20,6) NOT NULL CHECK (outstanding_amount >= 0 AND outstanding_amount <= original_amount),
  aging_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL CHECK (status IN ('open','disputed','paid','written_off','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,counterparty_id) REFERENCES master.counterparties(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_bank_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  bank_account_id uuid,
  bank_name text NOT NULL,
  account_reference_masked text NOT NULL,
  statement_date date NOT NULL,
  currency_code char(3) NOT NULL,
  statement_balance numeric(20,6) NOT NULL,
  book_balance numeric(20,6) NOT NULL,
  difference numeric(20,6) NOT NULL,
  source_document_id uuid,
  reconciliation_status text NOT NULL CHECK (reconciliation_status IN ('reconciled','difference_open','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,bank_account_id) REFERENCES treasury.bank_accounts(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_inventory_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  item_code text NOT NULL,
  item_description text NOT NULL,
  warehouse_code text,
  quantity numeric(20,6) NOT NULL,
  unit_cost numeric(20,6) NOT NULL,
  total_cost numeric(20,6) NOT NULL,
  currency_code char(3) NOT NULL,
  valuation_method text NOT NULL,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id),
  CHECK (abs(total_cost - quantity * unit_cost) <= 0.01)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_asset_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  asset_code text NOT NULL,
  description text NOT NULL,
  acquisition_date date,
  cost_basis numeric(20,6) NOT NULL,
  accumulated_depreciation numeric(20,6) NOT NULL DEFAULT 0,
  useful_life_months integer,
  currency_code char(3) NOT NULL,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id),
  CHECK (accumulated_depreciation <= cost_basis)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_debt_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  lender_name text NOT NULL,
  facility_reference text,
  principal_outstanding numeric(20,6) NOT NULL CHECK (principal_outstanding >= 0),
  interest_accrued numeric(20,6) NOT NULL DEFAULT 0 CHECK (interest_accrued >= 0),
  currency_code char(3) NOT NULL,
  maturity_date date,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_payroll_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  employee_reference text NOT NULL,
  liability_type text NOT NULL,
  amount numeric(20,6) NOT NULL CHECK (amount >= 0),
  currency_code char(3) NOT NULL,
  as_of_date date NOT NULL,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_tax_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  tax_type text NOT NULL,
  period_code text NOT NULL,
  amount_due numeric(20,6) NOT NULL DEFAULT 0,
  amount_favorable numeric(20,6) NOT NULL DEFAULT 0,
  currency_code char(3) NOT NULL,
  due_date date,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id),
  CHECK (amount_due >= 0 AND amount_favorable >= 0)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_equity_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  equity_type text NOT NULL,
  partner_reference text,
  amount numeric(20,6) NOT NULL,
  currency_code char(3) NOT NULL,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.opening_estimate_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  onboarding_case_id uuid NOT NULL,
  estimate_type text NOT NULL,
  description text NOT NULL,
  amount numeric(20,6) NOT NULL,
  currency_code char(3) NOT NULL,
  methodology_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  source_document_id uuid,
  status text NOT NULL CHECK (status IN ('unverified','verified','review')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,legal_entity_id) REFERENCES tenancy.legal_entities(organization_id,id),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  FOREIGN KEY (organization_id,source_document_id) REFERENCES documents.documents(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.migration_reconciliations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  migration_batch_id uuid NOT NULL,
  reconciliation_key text NOT NULL,
  source_total numeric(20,6) NOT NULL,
  target_total numeric(20,6) NOT NULL,
  difference numeric(20,6) NOT NULL,
  result text NOT NULL CHECK (result IN ('pass','fail','warning','review')),
  evidence_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  reviewed_by uuid REFERENCES identity.users(id),
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,migration_batch_id) REFERENCES onboarding.migration_batches(organization_id,id)
);

CREATE TABLE IF NOT EXISTS onboarding.readiness_checks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  onboarding_case_id uuid NOT NULL,
  check_key text NOT NULL,
  check_domain text NOT NULL,
  status text NOT NULL CHECK (status IN ('pass','fail','warning','not_applicable','unknown')),
  is_blocking boolean NOT NULL DEFAULT true,
  evidence_refs jsonb NOT NULL DEFAULT '[]'::jsonb,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  checked_by uuid REFERENCES identity.users(id),
  checked_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id,onboarding_case_id) REFERENCES onboarding.onboarding_cases(organization_id,id),
  UNIQUE (organization_id,onboarding_case_id,check_key)
);

DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT unnest(ARRAY[
    'onboarding_cases','accounting_books','chart_account_mappings','migration_batches',
    'opening_balance_batches','opening_balance_lines','opening_subledger_items',
    'opening_bank_positions','opening_inventory_positions','opening_asset_positions',
    'opening_debt_positions','opening_payroll_positions','opening_tax_positions',
    'opening_equity_positions','opening_estimate_positions','migration_reconciliations',
    'readiness_checks'
  ]) AS table_name
  LOOP
    EXECUTE format('ALTER TABLE onboarding.%I ENABLE ROW LEVEL SECURITY',r.table_name);
    EXECUTE format('ALTER TABLE onboarding.%I FORCE ROW LEVEL SECURITY',r.table_name);
    EXECUTE format('CREATE POLICY %I ON onboarding.%I USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id())',
      'tenant_'||r.table_name,r.table_name);
  END LOOP;
END $$;

CREATE INDEX IF NOT EXISTS ix_onboarding_cases_entity_status ON onboarding.onboarding_cases(organization_id,legal_entity_id,status);
CREATE INDEX IF NOT EXISTS ix_onboarding_cases_cutover ON onboarding.onboarding_cases(organization_id,accounting_cutover_date);
CREATE INDEX IF NOT EXISTS ix_opening_batches_case_status ON onboarding.opening_balance_batches(organization_id,onboarding_case_id,status);
CREATE INDEX IF NOT EXISTS ix_opening_lines_account ON onboarding.opening_balance_lines(organization_id,account_id);
CREATE INDEX IF NOT EXISTS ix_open_subledger_due ON onboarding.opening_subledger_items(organization_id,subledger_type,due_on);
CREATE INDEX IF NOT EXISTS ix_readiness_case_status ON onboarding.readiness_checks(organization_id,onboarding_case_id,status);

COMMIT;
