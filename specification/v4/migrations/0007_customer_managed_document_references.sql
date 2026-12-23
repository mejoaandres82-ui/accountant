-- NODALTRA Accounting OS — customer-managed document references (no object storage dependency).
-- This migration records controlled references to files held in a customer's own storage.
-- It does not copy, fetch, proxy, scan, or store the referenced file bytes.
BEGIN;

CREATE TABLE IF NOT EXISTS documents.external_references (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid,
  document_type text NOT NULL CHECK (document_type IN (
    'unclassified','invoice','receipt','bank_statement','payroll_support','contract','other'
  )),
  source_provider text NOT NULL CHECK (source_provider IN (
    'google_drive','microsoft_onedrive','microsoft_sharepoint','dropbox','box'
  )),
  source_url text NOT NULL CHECK (
    length(source_url) BETWEEN 12 AND 2048
    AND source_url ~* '^https://(drive[.]google[.]com|docs[.]google[.]com|onedrive[.]live[.]com|1drv[.]ms|([a-z0-9-]+[.])+sharepoint[.]com|dropbox[.]com|www[.]dropbox[.]com|app[.]box[.]com)(/|[?]|$)'
  ),
  display_name text NOT NULL CHECK (length(display_name) BETWEEN 1 AND 180),
  status text NOT NULL DEFAULT 'pending_review' CHECK (
    status IN ('pending_review','needs_access','archived')
  ),
  submitted_by_user_id uuid NOT NULL REFERENCES identity.users(id),
  idempotency_key text NOT NULL CHECK (length(idempotency_key) BETWEEN 16 AND 128),
  request_hash char(64) NOT NULL CHECK (request_hash ~ '^[a-f0-9]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_external_references_organization_id_id UNIQUE (organization_id,id),
  CONSTRAINT fk_external_references_legal_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT uq_external_reference_idempotency
    UNIQUE (organization_id,submitted_by_user_id,idempotency_key)
);

CREATE INDEX IF NOT EXISTS ix_external_references_workbench
  ON documents.external_references (organization_id,created_at DESC,id DESC);

ALTER TABLE documents.external_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE documents.external_references FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_external_document_references
  ON documents.external_references
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

GRANT SELECT,INSERT ON documents.external_references TO nodaltra_api_runtime;
GRANT SELECT ON documents.external_references TO nodaltra_auditor_readonly;

COMMENT ON TABLE documents.external_references IS
  'Metadata and access-controlled URL references to customer-managed files. File bytes are never stored or fetched by Accountant OS.';
COMMENT ON COLUMN documents.external_references.source_url IS
  'Sensitive customer-managed URL. Do not include this value in logs, audit events, outbox payloads, or analytics.';

COMMIT;
