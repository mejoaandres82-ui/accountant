-- NODALTRA Accounting OS — controlled posting hardening
-- Status: draft migration. Review and execute in a PostgreSQL staging environment before production.
-- Security assumption: app.organization_id and app.user_id are set transaction-locally by a trusted API
-- only after verifying the signed identity token and active organization membership.

BEGIN;

CREATE OR REPLACE FUNCTION platform.assert_actor_membership(p_org_id uuid, p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF platform.current_organization_id() IS DISTINCT FROM p_org_id
     OR platform.current_user_id() IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION 'Organization or actor context mismatch' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM identity.memberships m
     WHERE m.organization_id = p_org_id
       AND m.user_id = p_user_id
       AND m.status = 'active'
  ) THEN
    RAISE EXCEPTION 'Actor has no active membership in organization' USING ERRCODE = '42501';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION accounting.approve_journal_entry(
  p_entry_id uuid,
  p_org_id uuid,
  p_approver_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_transaction_id uuid;
  v_state text;
  v_workflow_case_id uuid;
  v_policy_id uuid;
  v_policy_version text;
  v_sod jsonb;
  v_initiator_id uuid;
  v_preparer_id uuid;
  v_required jsonb;
BEGIN
  PERFORM platform.assert_actor_membership(p_org_id, p_approver_id);

  SELECT transaction_id
    INTO v_transaction_id
    FROM accounting.journal_entries
   WHERE id = p_entry_id
     AND organization_id = p_org_id
     AND status = 'draft'
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Draft journal not found in organization scope' USING ERRCODE = 'P0002';
  END IF;

  SELECT id, state, approval_policy_id, approval_policy_version,
         initiator_user_id, preparer_user_id, required_checkpoints
    INTO v_workflow_case_id, v_state, v_policy_id, v_policy_version,
         v_initiator_id, v_preparer_id, v_required
    FROM workflow.workflow_cases
   WHERE transaction_id = v_transaction_id
     AND organization_id = p_org_id
   ORDER BY started_at DESC
   LIMIT 1;

  IF v_state IS NULL OR v_state NOT IN ('approved', 'completed') THEN
    RAISE EXCEPTION 'Workflow approval is incomplete' USING ERRCODE = '23514';
  END IF;

  IF v_required IS NULL OR jsonb_array_length(v_required) = 0 THEN
    RAISE EXCEPTION 'Workflow has no required-checkpoint policy' USING ERRCODE = '23514';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements_text(v_required) req(checkpoint_key)
     WHERE NOT EXISTS (
       SELECT 1 FROM controls.validation_runs vr
        WHERE vr.transaction_id=v_transaction_id
          AND vr.organization_id=p_org_id
          AND vr.checkpoint_key=req.checkpoint_key
          AND vr.status IN ('pass','warn','not_applicable')
          AND (vr.executed_at,vr.id)=(
            SELECT vr2.executed_at,vr2.id FROM controls.validation_runs vr2
             WHERE vr2.transaction_id=v_transaction_id
               AND vr2.organization_id=p_org_id
               AND vr2.checkpoint_key=req.checkpoint_key
             ORDER BY vr2.executed_at DESC,vr2.id DESC LIMIT 1
          )
     )
  ) THEN
    RAISE EXCEPTION 'Cannot approve journal: required checkpoint missing or not passing' USING ERRCODE = '23514';
  END IF;

  IF v_policy_id IS NULL AND v_required ? 'CP-09' THEN
    RAISE EXCEPTION 'Approval checkpoint CP-09 requires a versioned approval policy' USING ERRCODE = '23514';
  END IF;

  IF v_policy_id IS NOT NULL THEN
    SELECT sod_constraints
      INTO v_sod
      FROM workflow.approval_policies
     WHERE id = v_policy_id
       AND organization_id = p_org_id
       AND status = 'active'
       AND version_number::text = v_policy_version
       AND effective_from <= CURRENT_DATE
       AND (effective_to IS NULL OR effective_to >= CURRENT_DATE);

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Referenced approval policy is not active, current or version-matched' USING ERRCODE = '23514';
    END IF;

    IF COALESCE((v_sod ->> 'no_self_approval')::boolean, true)
       AND (p_approver_id = v_initiator_id OR p_approver_id = v_preparer_id) THEN
      RAISE EXCEPTION 'Segregation of duties prohibits self-approval' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM workflow.approvals a
     WHERE a.workflow_case_id = v_workflow_case_id
       AND a.organization_id = p_org_id
       AND a.approver_user_id = p_approver_id
       AND a.decision = 'approved'
  ) THEN
    RAISE EXCEPTION 'Approver is not recorded in the completed approval workflow' USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM (
        SELECT DISTINCT ON (checkpoint_key) checkpoint_key, status
          FROM controls.validation_runs
         WHERE transaction_id = v_transaction_id
           AND organization_id = p_org_id
         ORDER BY checkpoint_key, executed_at DESC, id DESC
      ) latest
     WHERE latest.status IN ('review', 'block')
  ) THEN
    RAISE EXCEPTION 'Transaction has unresolved REVIEW/BLOCK checkpoints' USING ERRCODE = '23514';
  END IF;

  PERFORM accounting.assert_journal_entry_balanced(p_entry_id, p_org_id);

  UPDATE accounting.journal_entries
     SET status = 'approved',
         approved_by = p_approver_id,
         approved_at = now()
   WHERE id = p_entry_id
     AND organization_id = p_org_id
     AND status = 'draft';
END;
$$;

CREATE OR REPLACE FUNCTION accounting.post_journal_entry(
  p_entry_id uuid,
  p_org_id uuid,
  p_actor_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_period_id uuid;
  v_status text;
  v_entity_id uuid;
  v_transaction_id uuid;
  v_entry_date date;
  v_required jsonb;
  v_journal_decision_case_id uuid;
  v_workflow_decision_case_id uuid;
  v_decision_required boolean;
  v_policy_id uuid;
  v_policy_version text;
  v_sod jsonb;
BEGIN
  PERFORM platform.assert_actor_membership(p_org_id, p_actor_id);

  SELECT period_id, status, legal_entity_id, transaction_id, entry_date, decision_case_id
    INTO v_period_id, v_status, v_entity_id, v_transaction_id, v_entry_date, v_journal_decision_case_id
    FROM accounting.journal_entries
   WHERE id = p_entry_id
     AND organization_id = p_org_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Journal entry not found in organization scope' USING ERRCODE = 'P0002';
  END IF;

  IF v_status <> 'approved' THEN
    RAISE EXCEPTION 'Journal entry must be approved before posting' USING ERRCODE = '23514';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM config.accounting_periods p
     WHERE p.id = v_period_id
       AND p.organization_id = p_org_id
       AND p.legal_entity_id = v_entity_id
       AND p.status = 'open'
       AND v_entry_date BETWEEN p.starts_on AND p.ends_on
  ) THEN
    RAISE EXCEPTION 'Accounting period is not open or entry date is outside the period' USING ERRCODE = '23514';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM operations.transactions t
     WHERE t.id = v_transaction_id
       AND t.organization_id = p_org_id
       AND t.legal_entity_id = v_entity_id
       AND t.status = 'approved'
  ) THEN
    RAISE EXCEPTION 'Source transaction is not approved' USING ERRCODE = '23514';
  END IF;

  SELECT required_checkpoints, decision_required, decision_case_id,
         approval_policy_id, approval_policy_version
    INTO v_required, v_decision_required, v_workflow_decision_case_id,
         v_policy_id, v_policy_version
    FROM workflow.workflow_cases
   WHERE transaction_id = v_transaction_id
     AND organization_id = p_org_id
     AND state IN ('approved', 'completed')
   ORDER BY started_at DESC
   LIMIT 1;

  IF v_required IS NULL OR jsonb_array_length(v_required) = 0 THEN
    RAISE EXCEPTION 'Approved workflow and non-empty checkpoint policy not found' USING ERRCODE = '23514';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements_text(v_required) req(checkpoint_key)
     WHERE NOT EXISTS (
       SELECT 1
         FROM controls.validation_runs vr
        WHERE vr.transaction_id = v_transaction_id
          AND vr.organization_id = p_org_id
          AND vr.checkpoint_key = req.checkpoint_key
          AND vr.status IN ('pass', 'warn', 'not_applicable')
          AND (vr.executed_at, vr.id) = (
            SELECT vr2.executed_at, vr2.id
              FROM controls.validation_runs vr2
             WHERE vr2.transaction_id = v_transaction_id
               AND vr2.organization_id = p_org_id
               AND vr2.checkpoint_key = req.checkpoint_key
             ORDER BY vr2.executed_at DESC, vr2.id DESC
             LIMIT 1
          )
     )
  ) THEN
    RAISE EXCEPTION 'One or more required checkpoints are missing or not passing' USING ERRCODE = '23514';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM (
        SELECT DISTINCT ON (checkpoint_key) checkpoint_key, status
          FROM controls.validation_runs
         WHERE transaction_id = v_transaction_id
           AND organization_id = p_org_id
         ORDER BY checkpoint_key, executed_at DESC, id DESC
      ) latest
     WHERE latest.status IN ('review', 'block')
  ) THEN
    RAISE EXCEPTION 'Latest checkpoint results contain REVIEW/BLOCK' USING ERRCODE = '23514';
  END IF;

  IF COALESCE(v_decision_required, false) THEN
    IF COALESCE(v_journal_decision_case_id, v_workflow_decision_case_id) IS NULL THEN
      RAISE EXCEPTION 'Workflow requires a professional decision but no decision case is linked' USING ERRCODE = '23514';
    END IF;

    IF v_journal_decision_case_id IS NOT NULL
       AND v_workflow_decision_case_id IS NOT NULL
       AND v_journal_decision_case_id <> v_workflow_decision_case_id THEN
      RAISE EXCEPTION 'Journal decision case differs from workflow decision case' USING ERRCODE = '23514';
    END IF;

    IF NOT EXISTS (
      SELECT 1
        FROM decision.decision_cases d
        JOIN accounting.journal_entries je
          ON je.id = p_entry_id AND je.organization_id = p_org_id
       WHERE d.id = COALESCE(v_journal_decision_case_id, v_workflow_decision_case_id)
         AND d.organization_id = p_org_id
         AND d.legal_entity_id = v_entity_id
         AND d.source_transaction_id = v_transaction_id
         AND d.status = 'decided'
         AND d.decision_code IN ('approve', 'select_alternative')
         AND d.snapshot_hash = je.source_snapshot_hash
    ) THEN
      RAISE EXCEPTION 'Professional decision missing, rejected, stale or not bound to this transaction snapshot' USING ERRCODE = '23514';
    END IF;
  ELSIF v_journal_decision_case_id IS NOT NULL THEN
    RAISE EXCEPTION 'Journal has a decision case but workflow does not declare a required decision gate' USING ERRCODE = '23514';
  END IF;

  IF v_policy_id IS NOT NULL THEN
    SELECT sod_constraints
      INTO v_sod
      FROM workflow.approval_policies
     WHERE id = v_policy_id
       AND organization_id = p_org_id
       AND status = 'active'
       AND version_number::text = v_policy_version
       AND effective_from <= CURRENT_DATE
       AND (effective_to IS NULL OR effective_to >= CURRENT_DATE);

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Approval policy is not active/current at posting' USING ERRCODE = '23514';
    END IF;

    IF COALESCE((v_sod ->> 'separate_poster')::boolean, false)
       AND EXISTS (
         SELECT 1
           FROM workflow.approvals a
           JOIN workflow.workflow_cases w ON w.id = a.workflow_case_id
          WHERE w.transaction_id = v_transaction_id
            AND w.organization_id = p_org_id
            AND a.organization_id = p_org_id
            AND a.approver_user_id = p_actor_id
            AND a.decision = 'approved'
       ) THEN
      RAISE EXCEPTION 'Segregation of duties prohibits approver from posting' USING ERRCODE = '42501';
    END IF;
  END IF;

  PERFORM accounting.assert_journal_entry_balanced(p_entry_id, p_org_id);

  UPDATE accounting.journal_entries
     SET status = 'posted', posted_at = now(), posted_by = p_actor_id
   WHERE id = p_entry_id AND organization_id = p_org_id;

  UPDATE operations.transactions
     SET status = 'posted'
   WHERE id = v_transaction_id
     AND organization_id = p_org_id
     AND status = 'approved';
END;
$$;

-- SECURITY DEFINER functions must not be executable by PUBLIC.
REVOKE ALL ON FUNCTION platform.assert_actor_membership(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.assert_journal_entry_balanced(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.guard_posted_journal() FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.approve_journal_entry(uuid, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.post_journal_entry(uuid, uuid, uuid) FROM PUBLIC;

COMMIT;