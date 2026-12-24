-- NODALTRA Accounting OS — bank account registration and separate human verification
BEGIN;

ALTER TABLE treasury.bank_accounts
  ADD COLUMN IF NOT EXISTS created_by uuid REFERENCES identity.users(id);

CREATE TABLE IF NOT EXISTS treasury.bank_account_verification_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  bank_account_id uuid NOT NULL,
  actor_id uuid NOT NULL REFERENCES identity.users(id),
  decision text NOT NULL CHECK (decision IN ('verified','blocked')),
  verification_method text NOT NULL CHECK (
    verification_method IN ('bank_statement_review','bank_portal_confirmation','in_person_confirmation')
  ),
  review_note text NOT NULL CHECK (length(btrim(review_note)) BETWEEN 10 AND 1000),
  source_reference_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_bank_account_verification_events_org_id UNIQUE (organization_id,id),
  CONSTRAINT fk_bank_account_verification_event_account
    FOREIGN KEY (organization_id,bank_account_id)
    REFERENCES treasury.bank_accounts(organization_id,id),
  CONSTRAINT fk_bank_account_verification_event_source
    FOREIGN KEY (organization_id,source_reference_id)
    REFERENCES documents.external_references(organization_id,id)
);

CREATE INDEX IF NOT EXISTS ix_bank_account_verification_events_account
  ON treasury.bank_account_verification_events(organization_id,bank_account_id,created_at DESC);

ALTER TABLE treasury.bank_account_verification_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE treasury.bank_account_verification_events FORCE ROW LEVEL SECURITY;
CREATE POLICY bank_account_verification_events_tenant
  ON treasury.bank_account_verification_events
  USING (organization_id=platform.current_organization_id())
  WITH CHECK (organization_id=platform.current_organization_id());

INSERT INTO security.role_permissions(role_key,permission_key,effect) VALUES
  ('accountant','treasury.account.manage','allow'),
  ('reviewer','treasury.account.verify','allow')
ON CONFLICT(role_key,permission_key) DO UPDATE SET effect=EXCLUDED.effect;

-- API can register masked references and change only the verification state.
-- A separate reviewer verifies accounts; raw account numbers are never stored.
GRANT USAGE ON SCHEMA treasury TO nodaltra_api_runtime;
GRANT INSERT ON treasury.bank_accounts TO nodaltra_api_runtime;
GRANT UPDATE(verification_status) ON treasury.bank_accounts TO nodaltra_api_runtime;
GRANT SELECT,INSERT ON treasury.bank_account_verification_events TO nodaltra_api_runtime;

COMMIT;
