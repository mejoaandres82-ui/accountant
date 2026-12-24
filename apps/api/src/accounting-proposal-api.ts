import { authenticate } from "./auth";
import { assembleProposal, type AccountingProposal } from "./accounting-proposal";
import { assertUuid, getDb } from "./db";
import { HttpError } from "./errors";
import { decideReview, resubmitReview, type ProposalReview, type ReviewDecision } from "./proposal-review";
import type { ClassificationInput, ClassificationRule } from "./classification-suggestions";
import type { ReconciliationRow } from "./bank-reconciliation";
import type { Env } from "./types";

interface ProposalInput {
  legalEntityId: string;
  periodCode: string;
  entries: ClassificationInput[];
  rules: ClassificationRule[];
  bank: ReconciliationRow[];
  ledger: ReconciliationRow[];
}
interface PersistedProposalPayload {
  schemaVersion: 1;
  inputs: Omit<ProposalInput, "legalEntityId" | "periodCode">;
  proposal: AccountingProposal;
}
type ContextRow = { user_id: string; scopes?: unknown };

function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_REQUEST", "A JSON object is required.");
  }
  return value as Record<string, unknown>;
}

async function readBody(request: Request): Promise<Record<string, unknown>> {
  const raw = await request.text();
  if (raw.length > 250000) throw new HttpError(413, "BODY_TOO_LARGE", "Request is too large.");
  let parsed: unknown;
  try { parsed = JSON.parse(raw); }
  catch { throw new HttpError(400, "INVALID_JSON", "Valid JSON is required."); }
  return object(parsed);
}

function array<T>(value: unknown, name: string, maximum = 500): T[] {
  if (!Array.isArray(value) || value.length > maximum) {
    throw new HttpError(400, "INVALID_" + name.toUpperCase(), name + " must be an array with at most " + maximum + " items.");
  }
  return value as T[];
}

function parseProposalInput(body: Record<string, unknown>): ProposalInput {
  if (typeof body.legalEntityId !== "string") {
    throw new HttpError(400, "LEGAL_ENTITY_REQUIRED", "A legal entity is required.");
  }
  if (typeof body.periodCode !== "string" || !/^\d{4}-(0[1-9]|1[0-2])$/.test(body.periodCode)) {
    throw new HttpError(400, "INVALID_PERIOD", "Use an accounting period in YYYY-MM format.");
  }
  return {
    legalEntityId: assertUuid(body.legalEntityId),
    periodCode: body.periodCode,
    entries: array<ClassificationInput>(body.entries, "entries"),
    rules: array<ClassificationRule>(body.rules, "rules"),
    bank: array<ReconciliationRow>(body.bank, "bank"),
    ledger: array<ReconciliationRow>(body.ledger, "ledger")
  };
}

async function sha256(value: unknown): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify(value)));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}

function persistedPayload(id: string, input: ProposalInput, review?: ProposalReview): PersistedProposalPayload {
  let proposal: AccountingProposal;
  try {
    proposal = assembleProposal({
      id,
      legalEntityId: input.legalEntityId,
      period: input.periodCode,
      entries: input.entries,
      rules: input.rules,
      bank: input.bank,
      ledger: input.ledger
    });
  } catch (error) {
    throw new HttpError(400, "INVALID_PROPOSAL_INPUT", error instanceof Error ? error.message : "Proposal input is invalid.");
  }
  if (review) proposal = { ...proposal, review };
  return {
    schemaVersion: 1,
    inputs: { entries: input.entries, rules: input.rules, bank: input.bank, ledger: input.ledger },
    proposal
  };
}

function unpackPayload(value: unknown): PersistedProposalPayload {
  let parsed = value;
  if (typeof value === "string") {
    try { parsed = JSON.parse(value); }
    catch { throw new HttpError(500, "PROPOSAL_SNAPSHOT_INVALID", "The saved proposal snapshot cannot be read."); }
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new HttpError(500, "PROPOSAL_SNAPSHOT_INVALID", "The saved proposal snapshot cannot be read.");
  }
  const payload = parsed as PersistedProposalPayload;
  if (!payload.proposal || !payload.proposal.review || !Array.isArray(payload.proposal.blockingIssues)) {
    throw new HttpError(500, "PROPOSAL_SNAPSHOT_INVALID", "The saved proposal snapshot is incomplete.");
  }
  return payload;
}

async function establishContext(tx: any, organizationId: string, subject: string): Promise<ContextRow> {
  const rows = await tx.unsafe(
    "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
    [organizationId, subject]
  );
  const context = rows[0] as ContextRow | undefined;
  if (!context) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active organization membership is required.");
  return context;
}

async function permissions(tx: any): Promise<Record<string, boolean>> {
  const rows = await tx.unsafe(
    "SELECT platform.has_permission('journal.propose') AS can_propose, " +
    "platform.has_permission('decision.review') AS can_review, " +
    "platform.has_permission('decision.approve') AS can_approve, " +
    "platform.has_permission('legal_entity.read') AS can_read_all, " +
    "platform.has_permission('legal_entity.read_own') AS can_read_own"
  );
  return (rows[0] ?? {}) as Record<string, boolean>;
}

function assertEntityAccess(context: ContextRow, access: Record<string, boolean>, legalEntityId: string): void {
  if (access.can_read_all === true) return;
  const scopes = context.scopes && typeof context.scopes === "object"
    ? context.scopes as Record<string, unknown>
    : {};
  const allowed = Array.isArray(scopes.legalEntityIds)
    && scopes.legalEntityIds.some(value => typeof value === "string" && value.toLowerCase() === legalEntityId.toLowerCase());
  if (access.can_read_own !== true || !allowed) {
    throw new HttpError(403, "LEGAL_ENTITY_SCOPE_REQUIRED", "The legal entity is outside your assigned scope.");
  }
}

async function verifyPeriod(tx: any, organizationId: string, input: ProposalInput): Promise<string> {
  const periods = await tx.unsafe(
    "SELECT id,status FROM config.accounting_periods " +
    "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND period_code=$3 " +
    "ORDER BY created_at DESC LIMIT 2",
    [organizationId, input.legalEntityId, input.periodCode]
  );
  if (!periods.length) throw new HttpError(404, "ACCOUNTING_PERIOD_NOT_FOUND", "The accounting period was not found for this legal entity.");
  if (periods.length > 1) throw new HttpError(409, "ACCOUNTING_PERIOD_AMBIGUOUS", "More than one accounting period exists for this entity and period code.");
  if (periods[0].status === "closed") throw new HttpError(409, "ACCOUNTING_PERIOD_CLOSED", "A closed accounting period cannot accept new proposals.");
  return String(periods[0].id);
}

async function writeAudit(tx: any, organizationId: string, actorId: string, action: string,
  proposalId: string, traceId: string, metadata: Record<string, unknown>): Promise<void> {
  await tx.unsafe(
    "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
    "VALUES ($1::uuid,'user',$2,$3,'accounting_proposal',$4::uuid,$5::uuid,$6::jsonb)",
    [organizationId, actorId, action, proposalId, traceId, JSON.stringify(metadata)]
  );
}

async function writeOutbox(tx: any, organizationId: string, proposalId: string,
  eventType: string, payload: Record<string, unknown>): Promise<void> {
  await tx.unsafe(
    "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) " +
    "VALUES ($1::uuid,'accounting_proposal',$2::uuid,$3,$4::jsonb,now(),0)",
    [organizationId, proposalId, eventType, JSON.stringify(payload)]
  );
}

function responseSummary(payload: PersistedProposalPayload) {
  return {
    proposalId: payload.proposal.id,
    legalEntityId: payload.proposal.legalEntityId,
    periodCode: payload.proposal.period,
    state: payload.proposal.review.state,
    revision: payload.proposal.review.revision,
    blockingIssues: payload.proposal.blockingIssues,
    classificationCount: payload.proposal.classifications.length,
    reconciliationCounts: payload.proposal.reconciliation.counts,
    requiresReview: payload.proposal.reconciliation.requiresReview,
    postingAllowed: false
  };
}

export async function createAccountingProposal(
  request: Request, env: Env, orgId: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const body = await readBody(request);
  const input = parseProposalInput(body);
  const idempotencyKey = request.headers.get("idempotency-key")?.trim() ?? "";
  if (!/^[A-Za-z0-9._:-]{8,128}$/.test(idempotencyKey)) {
    throw new HttpError(400, "IDEMPOTENCY_KEY_REQUIRED", "Provide an Idempotency-Key between 8 and 128 safe characters.");
  }
  const inputHash = await sha256(input);
  const proposalId = crypto.randomUUID();
  const payload = persistedPayload(proposalId, input);
  const result = await getDb(env).begin(async (tx: any) => {
    const context = await establishContext(tx, organizationId, auth.subject);
    const access = await permissions(tx);
    if (access.can_propose !== true) throw new HttpError(403, "PERMISSION_DENIED", "The journal.propose permission is required.");
    assertEntityAccess(context, access, input.legalEntityId);
    const periodId = await verifyPeriod(tx, organizationId, input);
    const inserted = await tx.unsafe(
      "INSERT INTO accounting.accounting_proposals " +
      "(id,organization_id,legal_entity_id,period_id,period_code,state,revision,proposal_payload,input_hash,idempotency_key,created_by) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,$4::uuid,$5,'pending',1,$6::jsonb,$7,$8,$9::uuid) " +
      "ON CONFLICT (organization_id,created_by,idempotency_key) DO NOTHING " +
      "RETURNING id,state,revision,proposal_payload",
      [proposalId, organizationId, input.legalEntityId, periodId, input.periodCode, JSON.stringify(payload),
        inputHash, idempotencyKey, String(context.user_id)]
    );
    if (!inserted.length) {
      const existing = await tx.unsafe(
        "SELECT id,state,revision,proposal_payload,input_hash FROM accounting.accounting_proposals " +
        "WHERE organization_id=$1::uuid AND created_by=$2::uuid AND idempotency_key=$3",
        [organizationId, String(context.user_id), idempotencyKey]
      );
      if (!existing.length || String(existing[0].input_hash).trim() !== inputHash) {
        throw new HttpError(409, "IDEMPOTENCY_KEY_REUSED", "This Idempotency-Key was already used with different proposal data.");
      }
      return { payload: unpackPayload(existing[0].proposal_payload), replay: true };
    }
    await writeAudit(tx, organizationId, String(context.user_id), "accounting.proposal.created",
      proposalId, traceId, { periodCode: input.periodCode, state: "pending", inputHash });
    await writeOutbox(tx, organizationId, proposalId, "accounting.proposal.created",
      { proposalId, legalEntityId: input.legalEntityId, periodCode: input.periodCode, state: "pending" });
    return { payload, replay: false };
  });
  return Response.json({
    proposal: responseSummary(result.payload),
    idempotentReplay: result.replay,
    message: "Proposal persisted for review. No journal entry was created or posted."
  }, { status: result.replay ? 200 : 201, headers: { "Cache-Control": "no-store" } });
}

export async function listAccountingProposals(request: Request, env: Env, orgId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const url = new URL(request.url);
  const requestedLimit = Number.parseInt(url.searchParams.get("limit") ?? "30", 10);
  const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, requestedLimit)) : 30;
  const legalEntityRaw = url.searchParams.get("legalEntityId");
  const legalEntityId = legalEntityRaw ? assertUuid(legalEntityRaw) : null;
  const result = await getDb(env).begin(async (tx: any) => {
    const context = await establishContext(tx, organizationId, auth.subject);
    const access = await permissions(tx);
    if (access.can_propose !== true && access.can_review !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Proposal access is required.");
    }
    if (access.can_read_all !== true && access.can_read_own !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Legal entity read permission is required.");
    }
    const scopes = context.scopes && typeof context.scopes === "object"
      ? context.scopes as Record<string, unknown>
      : {};
    const allowedEntityIds = Array.isArray(scopes.legalEntityIds)
      ? scopes.legalEntityIds.filter((value): value is string =>
          typeof value === "string" && /^[0-9a-f-]{36}$/i.test(value))
      : [];
    if (legalEntityId) assertEntityAccess(context, access, legalEntityId);
    if (access.can_read_all !== true && allowedEntityIds.length === 0) {
      return {
        proposals: [],
        permissions: {
          canPropose: access.can_propose === true,
          canReview: access.can_review === true,
          canApprove: access.can_approve === true
        }
      };
    }
    const proposals = await tx.unsafe(
      "SELECT p.id,p.legal_entity_id,p.period_code,p.state,p.revision,p.created_at,p.updated_at," +
      "p.proposal_payload->'proposal'->'blockingIssues' AS blocking_issues," +
      "p.proposal_payload->'proposal'->'reconciliation'->'counts' AS reconciliation_counts," +
      "jsonb_array_length(p.proposal_payload->'proposal'->'classifications') AS classification_count " +
      "FROM accounting.accounting_proposals p " +
      "WHERE p.organization_id=$1::uuid AND ($2::boolean OR p.legal_entity_id=ANY($3::uuid[])) " +
      "AND ($4::uuid IS NULL OR p.legal_entity_id=$4::uuid) " +
      "ORDER BY p.updated_at DESC,p.id DESC LIMIT $5",
      [organizationId, access.can_read_all === true, allowedEntityIds, legalEntityId, limit]
    );
    return {
      proposals,
      permissions: {
        canPropose: access.can_propose === true,
        canReview: access.can_review === true,
        canApprove: access.can_approve === true
      }
    };
  });
  return Response.json({ organizationId, ...result }, { headers: { "Cache-Control": "no-store" } });
}

export async function reviewAccountingProposal(
  request: Request, env: Env, orgId: string, proposalIdRaw: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const proposalId = assertUuid(proposalIdRaw);
  const body = await readBody(request);
  const expectedRevision = body.expectedRevision;
  const decision = body.decision;
  const note = body.note === undefined ? null : body.note;
  if (!Number.isSafeInteger(expectedRevision) || (expectedRevision as number) < 1) {
    throw new HttpError(400, "INVALID_REVISION", "A positive expectedRevision is required.");
  }
  if (decision !== "approve" && decision !== "reject" && decision !== "request_correction") {
    throw new HttpError(400, "INVALID_DECISION", "Decision must be approve, reject or request_correction.");
  }
  if (note !== null && typeof note !== "string") throw new HttpError(400, "INVALID_NOTE", "Note must be a string or null.");
  const updated = await getDb(env).begin(async (tx: any) => {
    const context = await establishContext(tx, organizationId, auth.subject);
    const access = await permissions(tx);
    if (access.can_review !== true) throw new HttpError(403, "PERMISSION_DENIED", "The decision.review permission is required.");
    if (decision === "approve" && access.can_approve !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The decision.approve permission is required to approve a proposal.");
    }
    const rows = await tx.unsafe(
      "SELECT id,legal_entity_id,state,revision,proposal_payload FROM accounting.accounting_proposals " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
      [organizationId, proposalId]
    );
    const row = rows[0];
    if (!row) throw new HttpError(404, "PROPOSAL_NOT_FOUND", "The accounting proposal was not found.");
    assertEntityAccess(context, access, String(row.legal_entity_id));
    const payload = unpackPayload(row.proposal_payload);
    if (decision === "approve" && payload.proposal.blockingIssues.length) {
      throw new HttpError(409, "PROPOSAL_BLOCKED", "Blocking issues must be resolved before approval.");
    }
    let nextReview: ProposalReview;
    try {
      nextReview = decideReview(payload.proposal.review, expectedRevision as number, String(context.user_id),
        decision as ReviewDecision, note as string | null);
    } catch (error) {
      throw new HttpError(409, "REVIEW_CONFLICT", error instanceof Error ? error.message : "The review state changed.");
    }
    const nextPayload: PersistedProposalPayload = {
      ...payload,
      proposal: { ...payload.proposal, review: nextReview }
    };
    await tx.unsafe(
      "UPDATE accounting.accounting_proposals SET state=$3,revision=$4,proposal_payload=$5::jsonb,updated_at=now() " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid",
      [organizationId, proposalId, nextReview.state, nextReview.revision, JSON.stringify(nextPayload)]
    );
    await tx.unsafe(
      "INSERT INTO accounting.proposal_review_events (organization_id,proposal_id,revision,actor_id,decision,note) " +
      "VALUES ($1::uuid,$2::uuid,$3,$4::uuid,$5,$6)",
      [organizationId, proposalId, nextReview.revision, String(context.user_id), decision, note]
    );
    await writeAudit(tx, organizationId, String(context.user_id), "accounting.proposal." + decision,
      proposalId, traceId, { state: nextReview.state, revision: nextReview.revision });
    await writeOutbox(tx, organizationId, proposalId, "accounting.proposal." + decision,
      { proposalId, state: nextReview.state, revision: nextReview.revision });
    return responseSummary(nextPayload);
  });
  return Response.json({
    proposal: updated,
    message: "Review decision persisted. This action does not create or post journal entries."
  }, { headers: { "Cache-Control": "no-store" } });
}

export async function resubmitAccountingProposal(
  request: Request, env: Env, orgId: string, proposalIdRaw: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const proposalId = assertUuid(proposalIdRaw);
  const body = await readBody(request);
  const expectedRevision = body.expectedRevision;
  if (!Number.isSafeInteger(expectedRevision) || (expectedRevision as number) < 1) {
    throw new HttpError(400, "INVALID_REVISION", "A positive expectedRevision is required.");
  }
  const input = parseProposalInput(body);
  const inputHash = await sha256(input);
  const updated = await getDb(env).begin(async (tx: any) => {
    const context = await establishContext(tx, organizationId, auth.subject);
    const access = await permissions(tx);
    if (access.can_propose !== true) throw new HttpError(403, "PERMISSION_DENIED", "The journal.propose permission is required to resubmit.");
    assertEntityAccess(context, access, input.legalEntityId);
    const rows = await tx.unsafe(
      "SELECT legal_entity_id,period_id,period_code,state,revision,proposal_payload FROM accounting.accounting_proposals " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
      [organizationId, proposalId]
    );
    const row = rows[0];
    if (!row) throw new HttpError(404, "PROPOSAL_NOT_FOUND", "The accounting proposal was not found.");
    if (String(row.legal_entity_id) !== input.legalEntityId || String(row.period_code) !== input.periodCode) {
      throw new HttpError(409, "PROPOSAL_SCOPE_IMMUTABLE", "A resubmission must keep the original legal entity and accounting period.");
    }
    const previous = unpackPayload(row.proposal_payload);
    let nextReview: ProposalReview;
    try { nextReview = resubmitReview(previous.proposal.review, expectedRevision as number); }
    catch (error) { throw new HttpError(409, "REVIEW_CONFLICT", error instanceof Error ? error.message : "The proposal cannot be resubmitted."); }
    const payload = persistedPayload(proposalId, input, nextReview);
    await tx.unsafe(
      "UPDATE accounting.accounting_proposals SET state='pending',revision=$3,proposal_payload=$4::jsonb,input_hash=$5,updated_at=now() " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid",
      [organizationId, proposalId, nextReview.revision, JSON.stringify(payload), inputHash]
    );
    await tx.unsafe(
      "INSERT INTO accounting.proposal_review_events (organization_id,proposal_id,revision,actor_id,decision,note) " +
      "VALUES ($1::uuid,$2::uuid,$3,$4::uuid,'resubmitted',NULL)",
      [organizationId, proposalId, nextReview.revision, String(context.user_id)]
    );
    await writeAudit(tx, organizationId, String(context.user_id), "accounting.proposal.resubmitted",
      proposalId, traceId, { state: "pending", revision: nextReview.revision, inputHash });
    await writeOutbox(tx, organizationId, proposalId, "accounting.proposal.resubmitted",
      { proposalId, state: "pending", revision: nextReview.revision });
    return responseSummary(payload);
  });
  return Response.json({
    proposal: updated,
    message: "Revised proposal persisted. Previous review events remain available; no journal entry was posted."
  }, { headers: { "Cache-Control": "no-store" } });
}
