-- NODALTRA Accounting OS — persisted accounting proposals and review history
-- Proposals are review artifacts only. This migration does not grant journal posting.
BEGIN;

CREATE TABLE IF NOT EXISTS accounting.accounting_proposals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES tenancy.organizations(id),
  legal_entity_id uuid NOT NULL,
  period_id uuid NOT NULL,
  period_code text NOT NULL CHECK (period_code ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
  state text NOT NULL DEFAULT 'pending'
    CHECK (state IN ('pending','approved','rejected','correction_requested')),
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  proposal_payload jsonb NOT NULL CHECK (jsonb_typeof(proposal_payload) = 'object'),
  input_hash char(64) NOT NULL CHECK (input_hash ~ '^[a-f0-9]{64}$'),
  idempotency_key text NOT NULL CHECK (length(idempotency_key) BETWEEN 8 AND 128),
  created_by uuid NOT NULL REFERENCES identity.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_accounting_proposals_org_id UNIQUE (organization_id,id),
  CONSTRAINT uq_accounting_proposals_idempotency UNIQUE (organization_id,created_by,idempotency_key),
  CONSTRAINT fk_accounting_proposals_entity
    FOREIGN KEY (organization_id,legal_entity_id)
    REFERENCES tenancy.legal_entities(organization_id,id),
  CONSTRAINT fk_accounting_proposals_period
    FOREIGN KEY (organization_id,period_id)
    REFERENCES config.accounting_periods(organization_id,id)
);

CREATE TABLE IF NOT EXISTS accounting.proposal_review_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  proposal_id uuid NOT NULL,
  revision integer NOT NULL CHECK (revision > 0),
  actor_id uuid NOT NULL REFERENCES identity.users(id),
  decision text NOT NULL CHECK (decision IN ('approve','reject','request_correction','resubmitted')),
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ck_proposal_review_event_note CHECK (
    decision IN ('approve','resubmitted')
    OR (note IS NOT NULL AND length(btrim(note)) BETWEEN 5 AND 1000)
  ),
  CONSTRAINT fk_proposal_review_events_proposal
    FOREIGN KEY (organization_id,proposal_id)
    REFERENCES accounting.accounting_proposals(organization_id,id)
);

CREATE INDEX IF NOT EXISTS ix_accounting_proposals_entity_period
  ON accounting.accounting_proposals(organization_id,legal_entity_id,period_id,created_at DESC);
CREATE INDEX IF NOT EXISTS ix_accounting_proposals_review_queue
  ON accounting.accounting_proposals(organization_id,state,updated_at DESC);
CREATE INDEX IF NOT EXISTS ix_proposal_review_events_proposal
  ON accounting.proposal_review_events(organization_id,proposal_id,created_at);

ALTER TABLE accounting.accounting_proposals ENABLE ROW LEVEL SECURITY;
ALTER TABLE accounting.accounting_proposals FORCE ROW LEVEL SECURITY;
CREATE POLICY accounting_proposals_select
  ON accounting.accounting_proposals FOR SELECT
  USING (
    organization_id=platform.current_organization_id()
    AND (platform.has_permission('journal.propose') OR platform.has_permission('decision.review'))
  );
CREATE POLICY accounting_proposals_insert
  ON accounting.accounting_proposals FOR INSERT
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND platform.has_permission('journal.propose')
  );
CREATE POLICY accounting_proposals_update
  ON accounting.accounting_proposals FOR UPDATE
  USING (
    organization_id=platform.current_organization_id()
    AND (platform.has_permission('journal.propose') OR platform.has_permission('decision.review'))
  )
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND (platform.has_permission('journal.propose') OR platform.has_permission('decision.review'))
  );

ALTER TABLE accounting.proposal_review_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE accounting.proposal_review_events FORCE ROW LEVEL SECURITY;
CREATE POLICY proposal_review_events_select
  ON accounting.proposal_review_events FOR SELECT
  USING (
    organization_id=platform.current_organization_id()
    AND (platform.has_permission('journal.propose') OR platform.has_permission('decision.review'))
  );
CREATE POLICY proposal_review_events_insert
  ON accounting.proposal_review_events FOR INSERT
  WITH CHECK (
    organization_id=platform.current_organization_id()
    AND (
      (decision='resubmitted' AND platform.has_permission('journal.propose'))
      OR (decision<>'resubmitted' AND platform.has_permission('decision.review'))
    )
  );

-- The API can persist and review proposals, but receives no journal-entry DML.
GRANT USAGE ON SCHEMA accounting,config TO nodaltra_api_runtime;
GRANT SELECT ON config.accounting_periods TO nodaltra_api_runtime;
GRANT SELECT,INSERT,UPDATE ON accounting.accounting_proposals TO nodaltra_api_runtime;
GRANT SELECT,INSERT ON accounting.proposal_review_events TO nodaltra_api_runtime;

COMMIT;
