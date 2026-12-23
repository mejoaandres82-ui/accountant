import { authenticate } from "./auth";
import type { TransactionSql } from "postgres";
import { assertUuid, getDb } from "./db";
import { HttpError } from "./errors";
import { parseNodaltraAgroEvent, sha256Hex } from "./agro-integration";
import type { Env } from "./types";

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}

function integrationToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, byte => byte.toString(16).padStart(2, "0")).join("");
}

function bearerToken(request: Request): string {
  const header = request.headers.get("authorization") ?? "";
  const match = header.match(/^Bearer ([a-f0-9]{64})$/i);
  if (!match) throw new HttpError(401, "INTEGRATION_AUTH_REQUIRED", "A valid NODALTRA Agro integration token is required.");
  return match[1]!.toLowerCase();
}

async function withIntegrationManager<T>(
  request: Request,
  env: Env,
  organizationIdRaw: string,
  callback: (tx: TransactionSql, actor: Record<string, unknown>) => Promise<T>
): Promise<T> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(organizationIdRaw);
  const result = await getDb(env).begin(async tx => {
    const context = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const actor = context[0] as Record<string, unknown> | undefined;
    if (!actor) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active organization membership is required.");
    const permission = await tx.unsafe("SELECT platform.has_permission('integration.manage') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to manage integrations.");
    }
    return callback(tx, actor);
  });
  return result as unknown as T;
}

export async function createNodaltraAgroConnection(
  request: Request, env: Env, organizationIdRaw: string, traceId: string
): Promise<Response> {
  let body: unknown;
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required."); }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw new HttpError(400, "INVALID_CONNECTION_REQUEST", "A JSON connection request is required.");
  }
  const input = body as Record<string, unknown>;
  const sourceTenantId = assertUuid(typeof input.sourceTenantId === "string" ? input.sourceTenantId : "");
  const legalEntityId = assertUuid(typeof input.legalEntityId === "string" ? input.legalEntityId : "");
  const token = integrationToken();
  const tokenHash = await sha256Hex(token);
  const connection = await withIntegrationManager(request, env, organizationIdRaw, async (tx, actor) => {
    const entity = await tx.unsafe(
      "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid AND status='active'",
      [organizationIdRaw, legalEntityId]
    );
    if (!entity.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The active legal entity was not found in this organization.");
    const rows = await tx.unsafe(
      "INSERT INTO integrations.nodaltra_agro_connections " +
      "(organization_id,legal_entity_id,source_tenant_id,token_hash,status) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,$4,'active') " +
      "ON CONFLICT (source_tenant_id) DO UPDATE SET " +
      "legal_entity_id=EXCLUDED.legal_entity_id,token_hash=EXCLUDED.token_hash,status='active'," +
      "updated_at=now(),last_seen_at=NULL,last_event_at=NULL " +
      "WHERE integrations.nodaltra_agro_connections.organization_id=EXCLUDED.organization_id " +
      "RETURNING id,source_tenant_id,legal_entity_id,status,created_at",
      [organizationIdRaw, legalEntityId, sourceTenantId, tokenHash]
    );
    if (!rows.length) {
      throw new HttpError(409, "AGRO_TENANT_ALREADY_MAPPED", "This Agro tenant is already connected to a different Accountant organization. Revoke its existing connection before remapping.");
    }
    const result = rows[0]!;
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,after_hash,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'integration.nodaltra_agro.connected','integration_connection',$3::uuid,$4,$5::uuid,$6::jsonb)",
      [organizationIdRaw, String(actor.user_id), result.id, tokenHash, traceId,
        JSON.stringify({ sourceTenantId, legalEntityId, provider: "nodaltra_agro", secretReturnedOnce: true })]
    );
    await tx.unsafe(
      "INSERT INTO security.events (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'NODALTRA_AGRO_CONNECTION_CREATED','INFO','SUCCESS',$3,$4::uuid,$5::jsonb)",
      [organizationIdRaw, String(actor.user_id), result.id, traceId,
        JSON.stringify({ sourceTenantId, legalEntityId })]
    );
    return result;
  });
  return json({
    connection,
    integrationToken: token,
    tokenDelivery: "returned_once",
    message: "Copy this token into the matching Agro tenant connector now. It cannot be read again; creating a new token rotates and revokes the previous one.",
    traceId
  }, 201);
}

export async function listNodaltraAgroConnections(
  request: Request, env: Env, organizationIdRaw: string
): Promise<Response> {
  const connections = await withIntegrationManager(request, env, organizationIdRaw, async tx => tx.unsafe(
    "SELECT id,source_tenant_id,legal_entity_id,status,created_at,updated_at,last_seen_at,last_event_at " +
    "FROM integrations.nodaltra_agro_connections WHERE organization_id=$1::uuid ORDER BY created_at DESC",
    [organizationIdRaw]
  ));
  return json({ connections });
}

export async function revokeNodaltraAgroConnection(
  request: Request, env: Env, organizationIdRaw: string, traceId: string
): Promise<Response> {
  let body: unknown;
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required."); }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw new HttpError(400, "INVALID_CONNECTION_REQUEST", "A JSON connection request is required.");
  }
  const sourceTenantId = assertUuid(typeof (body as Record<string, unknown>).sourceTenantId === "string"
    ? String((body as Record<string, unknown>).sourceTenantId) : "");
  const result = await withIntegrationManager(request, env, organizationIdRaw, async (tx, actor) => {
    const rows = await tx.unsafe(
      "UPDATE integrations.nodaltra_agro_connections SET status='revoked',token_hash=repeat('0',64),updated_at=now() " +
      "WHERE organization_id=$1::uuid AND source_tenant_id=$2::uuid RETURNING id",
      [organizationIdRaw, sourceTenantId]
    );
    if (!rows.length) throw new HttpError(404, "INTEGRATION_NOT_FOUND", "The NODALTRA Agro connection was not found.");
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'integration.nodaltra_agro.revoked','integration_connection',$3::uuid,$4::uuid,$5::jsonb)",
      [organizationIdRaw, String(actor.user_id), rows[0]!.id, traceId, JSON.stringify({ sourceTenantId })]
    );
    return rows[0]!;
  });
  return json({ revoked: true, connectionId: result.id, sourceTenantId, traceId });
}

export async function ingestNodaltraAgroEvent(
  request: Request, env: Env, traceId: string
): Promise<Response> {
  if (request.headers.has("origin")) {
    throw new HttpError(403, "BROWSER_ORIGIN_NOT_ALLOWED", "Machine-to-machine integration requests must not include a browser Origin header.");
  }
  const token = bearerToken(request);
  let body: unknown;
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON event body is required."); }
  const event = parseNodaltraAgroEvent(body);
  const [tokenHash, payloadHash] = await Promise.all([
    sha256Hex(token),
    sha256Hex(JSON.stringify(event))
  ]);
  const transactionTypeByEvent = {
    "agro.input_purchase": "purchase",
    "agro.loss_recorded": "inventory_loss",
    "agro.marketplace_settlement_issued": "sale",
    "agro.marketplace_payment_confirmed": "purchase"
  } as const;

  try {
    const rows = await getDb(env).unsafe(
      "SELECT * FROM integrations.ingest_nodaltra_agro_event(" +
      "$1::text,$2::uuid,$3::text,$4::text,$5::timestamptz,$6::text,$7::text,$8::date,$9::text,$10::numeric,$11::jsonb,$12::text,$13::uuid)",
      [
        tokenHash,event.sourceTenantId,event.externalEventId,event.eventType,event.occurredAt,
        event.description,transactionTypeByEvent[event.eventType],event.transaction.date,
        event.transaction.currencyCode,event.transaction.amountMxn,
        JSON.stringify(event.metadata),payloadHash,traceId
      ]
    );
    const row = rows[0];
    if (!row) throw new HttpError(500, "INGESTION_FAILED", "The integration event could not be accepted.");
    return json({
      accepted: true,
      duplicate: row.duplicate === true,
      provider: "nodaltra_agro",
      eventType: event.eventType,
      inboxEventId: row.inbox_event_id,
      economicEventId: row.economic_event_id,
      transactionId: row.transaction_id,
      organizationId: row.organization_id,
      legalEntityId: row.legal_entity_id,
      accountingStatus: "draft",
      autoPosted: false,
      traceId
    }, row.duplicate === true ? 200 : 202);
  } catch (error) {
    const code = (error as { code?: string })?.code;
    if (code === "42501") throw new HttpError(401, "INVALID_INTEGRATION_CREDENTIAL", "The NODALTRA Agro integration credential is invalid, revoked or not mapped to this tenant.");
    if (code === "22000") throw new HttpError(409, "IDEMPOTENCY_CONFLICT", "This external event ID was already received with a different payload.");
    if (code === "22023") throw new HttpError(400, "INVALID_AGRO_EVENT", "The event violates the NODALTRA Agro accounting integration contract.");
    throw error;
  }
}


export async function verifyNodaltraAgroConnectionToken(
  request: Request, env: Env, traceId: string
): Promise<Response> {
  if(request.headers.has("origin")) {
    throw new HttpError(403,"BROWSER_ORIGIN_NOT_ALLOWED","Machine-to-machine integration requests must not include a browser Origin header.");
  }
  const token=bearerToken(request);
  const url=new URL(request.url);
  const sourceTenantId=url.searchParams.get("sourceTenantId")||"";
  if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(sourceTenantId)) {
    throw new HttpError(400,"INVALID_SOURCE_TENANT","A valid sourceTenantId query parameter is required.");
  }
  const tokenHash=await sha256Hex(token);
  const rows=await getDb(env).unsafe(
    "SELECT * FROM integrations.get_nodaltra_agro_connection($1::text,$2::uuid)",
    [tokenHash,sourceTenantId]
  );
  if(!rows[0]) throw new HttpError(401,"INVALID_INTEGRATION_CREDENTIAL","The token is revoked or is not mapped to this Agro tenant.");
  return json({
    connected:true,provider:"nodaltra_agro",sourceTenantId,
    organizationId:rows[0].organization_id,legalEntityId:rows[0].legal_entity_id,traceId
  });
}
