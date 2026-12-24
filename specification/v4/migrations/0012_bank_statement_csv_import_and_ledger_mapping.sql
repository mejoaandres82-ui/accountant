-- NODALTRA Accounting OS — bank statement CSV intake and explicit ledger account mapping
-- Import stores normalized movement rows and file metadata only. CSV bytes are never retained.
BEGIN;

ALTER TABLE treasury.bank_statement_batches
  ALTER COLUMN source_document_id DROP NOT NULL;
ALTER TABLE treasury.bank_statement_batches
  ADD COLUMN IF NOT EXISTS source_reference_id uuid,
  ADD COLUMN IF NOT EXISTS source_sha256 char(64),
  ADD COLUMN IF NOT EXISTS source_file_name text;

ALTER TABLE treasury.bank_statement_batches
  ADD CONSTRAINT fk_bank_statement_batches_source_reference
  FOREIGN KEY (organization_id,source_reference_id)
  REFERENCES documents.external_references(organization_id,id);

ALTER TABLE treasury.bank_statement_batches
  ADD CONSTRAINT ck_bank_statement_batches_source_sha256
  CHECK (source_sha256 IS NULL OR source_sha256 ~ '^[a-f0-9]{64}$');

ALTER TABLE treasury.bank_statement_batches
  ADD CONSTRAINT ck_bank_statement_batches_source_file_name
  CHECK (source_file_name IS NULL OR length(source_file_name) BETWEEN 1 AND 180);

CREATE UNIQUE INDEX IF NOT EXISTS uq_bank_statement_import_source
  ON treasury.bank_statement_batches(organization_id,bank_account_id,source_sha256)
  WHERE source_sha256 IS NOT NULL;

ALTER TABLE treasury.bank_transactions
  ADD CONSTRAINT fk_bank_transactions_source_batch
  FOREIGN KEY (organization_id,source_batch_id)
  REFERENCES treasury.bank_statement_batches(organization_id,id) NOT VALID;

CREATE TABLE IF NOT EXISTS treasury.bank_account_ledger_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  legal_entity_id uuid NOT NULL,
  bank_account_id uuid NOT NULL,
  ledger_account_id uuid NOT NULL,
  reference_mode text NOT NULL DEFAULT 'transaction_number'
    CHECK (reference_mode IN ('transaction_number','entry_number')),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','retired')),
  effective_from date NOT NULL DEFAULT CURRENT_DATE,
  effective_to date,
  created_by uuid NOT NULL REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ck_bank_account_ledger_mapping_dates
    CHECK (effective_to IS NULL OR effective_to >= effective_from),
  CONSTRAINT uq_bank_account_ledger_mappings_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_account_ledger_mapping_bank_account
    FOREIGN KEY (organization_id,bank_account_id)
    REFERENCES treasury.bank_accounts(organization_id,id),
  CONSTRAINT fk_bank_account_ledger_mapping_chart_account
    FOREIGN KEY (organization_id,ledger_account_id)
    REFERENCES accounting.chart_accounts(organization_id,id),
  CONSTRAINT fk_bank_account_ledger_mapping_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_active_bank_account_ledger_mapping
  ON treasury.bank_account_ledger_mappings(organization_id,bank_account_id)
  WHERE status='active';
CREATE INDEX IF NOT EXISTS ix_bank_account_ledger_mapping_entity
  ON treasury.bank_account_ledger_mappings(organization_id,legal_entity_id,status);

ALTER TABLE treasury.bank_account_ledger_mappings ENABLE ROW LEVEL SECURITY;
ALTER TABLE treasury.bank_account_ledger_mappings FORCE ROW LEVEL SECURITY;
CREATE POLICY bank_account_ledger_mapping_tenant
  ON treasury.bank_account_ledger_mappings
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

-- The API can import statement rows, propose matches and update match status.
-- It cannot insert or mutate general-ledger entries or lines.
GRANT USAGE ON SCHEMA treasury,accounting,operations TO nodaltra_api_runtime;
GRANT SELECT ON treasury.bank_accounts,treasury.bank_statement_batches,
  treasury.bank_transactions,treasury.reconciliation_matches,
  accounting.chart_accounts,accounting.journal_entries,accounting.journal_lines,
  operations.transactions TO nodaltra_api_runtime;
GRANT INSERT ON treasury.bank_statement_batches,treasury.bank_transactions,
  treasury.reconciliation_matches TO nodaltra_api_runtime;
GRANT UPDATE(match_status) ON treasury.bank_transactions TO nodaltra_api_runtime;
GRANT UPDATE(status,approved_by) ON treasury.reconciliation_matches TO nodaltra_api_runtime;
GRANT SELECT,INSERT,UPDATE ON treasury.bank_account_ledger_mappings TO nodaltra_api_runtime;
GRANT SELECT ON documents.external_references TO nodaltra_api_runtime;


CREATE UNIQUE INDEX IF NOT EXISTS uq_active_reconciliation_bank_line
  ON treasury.reconciliation_matches(organization_id,bank_transaction_id,journal_line_id)
  WHERE status IN ('proposed','approved');

CREATE TABLE IF NOT EXISTS treasury.reconciliation_match_review_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  reconciliation_match_id uuid NOT NULL,
  actor_id uuid NOT NULL REFERENCES identity.users(id),
  decision text NOT NULL CHECK (decision IN ('approve','reject')),
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ck_reconciliation_match_review_note CHECK (
    decision='approve' OR (note IS NOT NULL AND length(btrim(note)) BETWEEN 5 AND 1000)
  ),
  CONSTRAINT uq_reconciliation_match_review_events_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_reconciliation_match_review_event_match
    FOREIGN KEY (organization_id,reconciliation_match_id)
    REFERENCES treasury.reconciliation_matches(organization_id,id)
);

ALTER TABLE treasury.reconciliation_match_review_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE treasury.reconciliation_match_review_events FORCE ROW LEVEL SECURITY;
CREATE POLICY reconciliation_match_review_events_tenant
  ON treasury.reconciliation_match_review_events
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

GRANT SELECT,INSERT ON treasury.reconciliation_match_review_events TO nodaltra_api_runtime;

COMMIT;
