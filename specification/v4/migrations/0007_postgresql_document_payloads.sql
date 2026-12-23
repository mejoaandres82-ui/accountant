-- NODALTRA Accounting OS — PostgreSQL-native document payload storage
-- R2-free storage mode. Payload bytes are stored transactionally with metadata
-- and remain subject to tenant RLS. The application cap is 10 MiB per object.
BEGIN;

CREATE TABLE IF NOT EXISTS documents.document_storage_payloads (
  organization_id uuid NOT NULL,
  storage_object_id uuid NOT NULL,
  content bytea NOT NULL,
  sha256 char(64) NOT NULL,
  byte_size bigint NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (organization_id, storage_object_id),
  CONSTRAINT fk_document_storage_payloads_storage_object
    FOREIGN KEY (organization_id, storage_object_id)
    REFERENCES documents.document_storage_objects (organization_id, id)
    ON DELETE CASCADE DEFERRABLE INITIALLY IMMEDIATE,
  CONSTRAINT ck_document_storage_payloads_size_positive
    CHECK (byte_size > 0),
  CONSTRAINT ck_document_storage_payloads_size_matches_content
    CHECK (octet_length(content) = byte_size),
  CONSTRAINT ck_document_storage_payloads_size_maximum
    CHECK (byte_size <= 10485760),
  CONSTRAINT ck_document_storage_payloads_sha256_format
    CHECK (sha256 ~ '^[0-9a-f]{64}$')
);

CREATE INDEX IF NOT EXISTS ix_document_storage_payloads_org_created
  ON documents.document_storage_payloads (organization_id, created_at DESC);

ALTER TABLE documents.document_storage_payloads ENABLE ROW LEVEL SECURITY;
ALTER TABLE documents.document_storage_payloads FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS org_scope_document_storage_payloads
  ON documents.document_storage_payloads;
CREATE POLICY org_scope_document_storage_payloads
  ON documents.document_storage_payloads
  USING (organization_id = platform.current_organization_id())
  WITH CHECK (organization_id = platform.current_organization_id());

-- The API can read and add storage references/payloads, but cannot mutate or
-- delete existing document bytes. Corrections use a new document record.
GRANT SELECT, INSERT ON documents.document_storage_objects
  TO nodaltra_api_runtime;
GRANT SELECT, INSERT ON documents.document_storage_payloads
  TO nodaltra_api_runtime;

COMMIT;
