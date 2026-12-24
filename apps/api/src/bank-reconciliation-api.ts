import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { HttpError } from "./errors";
import { reconcileBankLedger, type ReconciliationRow } from "./bank-reconciliation";
import type { Env } from "./types";

function rows(value: unknown): ReconciliationRow[] {
  if (!Array.isArray(value) || value.length > 500) throw new HttpError(400, "INVALID_ROWS", "Provide at most 500 rows per side.");
  return value as ReconciliationRow[];
}

// Preview only: no posting, persistence or bank connection. Entity scope is checked before calculation.
export async function previewBankReconciliation(request: Request, env: Env, orgId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const length = Number(request.headers.get("content-length") ?? "0");
  if (length > 250000) throw new HttpError(413, "BODY_TOO_LARGE", "Request is too large.");
  const raw = await request.text();
  if (raw.length > 250000) throw new HttpError(413, "BODY_TOO_LARGE", "Request is too large.");
  let body: Record<string, unknown>;
  try { body = JSON.parse(raw); } catch { throw new HttpError(400, "INVALID_JSON", "Valid JSON is required."); }
  if (!body || typeof body !== "object" || Array.isArray(body) || typeof body.legalEntityId !== "string")
    throw new HttpError(400, "INVALID_REQUEST", "A legal entity is required.");
  const entityId = assertUuid(body.legalEntityId);
  const bank = rows(body.bank);
  const ledger = rows(body.ledger);
  await getDb(env).begin(async tx => {
    const contexts = await tx.unsafe("SELECT * FROM platform.establish_request_context($1::uuid,$2)", [organizationId, auth.subject]);
    const ctx = contexts[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "Active membership required.");
    const permissions = await tx.unsafe("SELECT platform.has_permission('legal_entity.read') AS all_entities, platform.has_permission('legal_entity.read_own') AS own_entities");
    const all = permissions[0]?.all_entities === true;
    const own = permissions[0]?.own_entities === true;
    const scopes = ctx.scopes && typeof ctx.scopes === "object" ? ctx.scopes as Record<string, unknown> : {};
    const ids = Array.isArray(scopes.legalEntityIds) ? scopes.legalEntityIds.filter((v): v is string => typeof v === "string" && /^[0-9a-f-]{36}$/i.test(v)) : [];
    if (!all && !own) throw new HttpError(403, "PERMISSION_DENIED", "Entity access required.");
    if (!all && !ids.length) throw new HttpError(403, "PERMISSION_DENIED", "Entity access required.");
    const entities = await tx.unsafe("SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid AND status='active' AND ($3::boolean OR id=ANY($4::uuid[]))", [organizationId, entityId, all, ids]);
    if (!entities.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "Active entity not found.");
  });
  let result;
  try { result = reconcileBankLedger(bank, ledger); }
  catch { throw new HttpError(400, "INVALID_RECONCILIATION_ROWS", "Invalid or duplicate reconciliation rows."); }
  return Response.json({ organizationId, legalEntityId: entityId, mode: "preview", persisted: false, autoPosted: false, ...result });
}
