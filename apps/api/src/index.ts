import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { errorResponse, HttpError } from "./errors";
import { validateDocument } from "./document-validation";
import { parseDocumentListQuery } from "./document-query";
import type { Env } from "./types";

const DEFAULT_MAX_BYTES = 10 * 1024 * 1024;

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}

function allowedOrigins(env: Env): Set<string> {
  return new Set((env.CORS_ORIGINS ?? "").split(",").map((value) => value.trim()).filter(Boolean));
}

function maxDocumentBytes(env: Env): number {
  const configured = Number(env.MAX_DOCUMENT_BYTES ?? DEFAULT_MAX_BYTES);
  if (!Number.isSafeInteger(configured) || configured < 1024 || configured > 50 * 1024 * 1024) {
    throw new HttpError(503, "INVALID_UPLOAD_LIMIT", "The document upload limit is not configured correctly.");
  }
  return configured;
}

async function hashRequest(payload: { fileHash: string; legalEntityId: string | null; documentType: string }): Promise<string> {
  const canonical = JSON.stringify({
    fileHash: payload.fileHash,
    legalEntityId: payload.legalEntityId,
    documentType: payload.documentType
  });
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(canonical));
  return Array.from(new Uint8Array(digest), (value) => value.toString(16).padStart(2, "0")).join("");
}

function withSecurityHeaders(response: Response, request: Request, env: Env): Response {
  const headers = new Headers(response.headers);
  const origin = request.headers.get("origin");
  if (origin && allowedOrigins(env).has(origin)) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Vary", "Origin");
    headers.set("Access-Control-Allow-Methods", "GET,POST,OPTIONS");
    headers.set("Access-Control-Allow-Headers", "Authorization,Content-Type,Idempotency-Key,X-Request-Id");
    headers.set("Access-Control-Max-Age", "600");
  }
  headers.set("X-Content-Type-Options", "nosniff");
  headers.set("Referrer-Policy", "no-referrer");
  headers.set("Cache-Control", "no-store");
  return new Response(response.body, { status: response.status, statusText: response.statusText, headers });
}

function handleOptions(request: Request, env: Env): Response | undefined {
  if (request.method !== "OPTIONS") return undefined;
  const origin = request.headers.get("origin");
  if (!origin || !allowedOrigins(env).has(origin)) {
    return json({ error: { code: "CORS_ORIGIN_DENIED", message: "Origin is not allowed." } }, 403);
  }
  return new Response(null, { status: 204 });
}

async function getMemberships(request: Request, env: Env): Promise<Response> {
  const auth = await authenticate(request, env);
  const rows = await getDb(env).unsafe("SELECT * FROM platform.list_my_memberships($1)", [auth.subject]);
  return json({
    userId: rows[0]?.user_id ?? null,
    organizations: rows.map((row) => ({
      id: row.organization_id,
      name: row.organization_name,
      slug: row.organization_slug,
      role: row.role_key,
      scopes: row.scopes
    }))
  });
}

async function listLegalEntities(request: Request, env: Env, orgId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const entities = await getDb(env).begin(async (tx) => {
    await tx.unsafe("SELECT * FROM platform.establish_request_context($1::uuid,$2)", [organizationId, auth.subject]);
    const permission = await tx.unsafe("SELECT platform.has_permission('legal_entity.read') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to view legal entities.");
    }
    return tx.unsafe(
      "SELECT id,legal_name,rfc,entity_type,tax_regime_code,tax_postal_code,country_code,functional_currency,accounting_framework,status,effective_from,effective_to FROM tenancy.legal_entities WHERE organization_id=$1::uuid ORDER BY legal_name",
      [organizationId]
    );
  });
  return json({ organizationId, legalEntities: entities });
}

async function listDocuments(request: Request, env: Env, orgId: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const query = parseDocumentListQuery(new URL(request.url));

  const rows = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");

    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('document.read') AS can_read_all, platform.has_permission('document.read_own') AS can_read_own"
    );
    const canReadAll = permissions[0]?.can_read_all === true;
    const canReadOwn = permissions[0]?.can_read_own === true;
    if (!canReadAll && !canReadOwn) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to view documents.");
    }

    return tx.unsafe(
      `SELECT id,legal_entity_id,document_type,source_type,mime_type,file_size_bytes,sha256,
              received_at,document_date,status,metadata->>'originalFilename' AS original_filename,created_at
         FROM documents.documents
        WHERE organization_id=$1::uuid
          AND ($2::text IS NULL OR status=$2)
          AND ($3::text IS NULL OR document_type=$3)
          AND ($4::uuid IS NULL OR legal_entity_id=$4::uuid)
          AND ($5::boolean OR metadata->>'uploadedByUserId'=$6::text)
          AND ($7::timestamptz IS NULL OR (created_at,id)<($7::timestamptz,$8::uuid))
        ORDER BY created_at DESC,id DESC
        LIMIT $9`,
      [
        organizationId,
        query.status,
        query.documentType,
        query.legalEntityId,
        canReadAll,
        String(ctx.user_id),
        query.beforeCreatedAt,
        query.beforeId,
        query.limit + 1
      ]
    );
  });

  const hasMore = rows.length > query.limit;
  const page = hasMore ? rows.slice(0, query.limit) : rows;
  const documents = page.map((row) => ({
    id: row.id,
    legalEntityId: row.legal_entity_id,
    documentType: row.document_type,
    sourceType: row.source_type,
    mimeType: row.mime_type,
    byteLength: Number(row.file_size_bytes),
    sha256: String(row.sha256).trim(),
    receivedAt: row.received_at,
    documentDate: row.document_date,
    status: row.status,
    originalFilename: row.original_filename ?? null,
    createdAt: row.created_at
  }));

  const last = page.length ? page[page.length - 1] : null;
  const lastCreatedAt = last
    ? (last.created_at instanceof Date ? last.created_at.toISOString() : new Date(String(last.created_at)).toISOString())
    : null;
  const nextCursor = hasMore && last && lastCreatedAt
    ? `${lastCreatedAt}|${last.id}`
    : null;

  return json({
    organizationId,
    documents,
    pagination: { limit: query.limit, hasMore, nextCursor },
    traceId
  });
}

async function getDocument(request: Request, env: Env, orgId: string, documentIdRaw: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const documentId = assertUuid(documentIdRaw);

  const document = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");

    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('document.read') AS can_read_all, platform.has_permission('document.read_own') AS can_read_own"
    );
    const canReadAll = permissions[0]?.can_read_all === true;
    const canReadOwn = permissions[0]?.can_read_own === true;
    if (!canReadAll && !canReadOwn) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to view documents.");
    }

    const rows = await tx.unsafe(
      `SELECT id,legal_entity_id,document_type,source_type,mime_type,file_size_bytes,sha256,
              received_at,document_date,status,metadata->>'originalFilename' AS original_filename,
              metadata->>'scanStatus' AS scan_status,created_at
         FROM documents.documents
        WHERE organization_id=$1::uuid AND id=$2::uuid
          AND ($3::boolean OR metadata->>'uploadedByUserId'=$4::text)`,
      [organizationId, documentId, canReadAll, String(ctx.user_id)]
    );
    return rows[0] ?? null;
  });

  if (!document) throw new HttpError(404, "DOCUMENT_NOT_FOUND", "The document was not found.");
  return json({
    document: {
      id: document.id,
      legalEntityId: document.legal_entity_id,
      documentType: document.document_type,
      sourceType: document.source_type,
      mimeType: document.mime_type,
      byteLength: Number(document.file_size_bytes),
      sha256: String(document.sha256).trim(),
      receivedAt: document.received_at,
      documentDate: document.document_date,
      status: document.status,
      originalFilename: document.original_filename ?? null,
      scanStatus: document.scan_status ?? "pending",
      createdAt: document.created_at
    },
    traceId
  });
}

async function uploadDocument(request: Request, env: Env, orgId: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  if (!env.DOCUMENTS) throw new HttpError(503, "DOCUMENT_STORAGE_NOT_CONFIGURED", "Document storage is not configured.");

  const maxBytes = maxDocumentBytes(env);
  const contentLengthHeader = request.headers.get("content-length");
  if (!contentLengthHeader) {
    throw new HttpError(411, "CONTENT_LENGTH_REQUIRED", "Content-Length is required for document uploads.");
  }
  const contentLength = Number(contentLengthHeader);
  if (!Number.isSafeInteger(contentLength) || contentLength < 1 || contentLength > maxBytes + 128 * 1024) {
    throw new HttpError(413, "DOCUMENT_SIZE_NOT_ALLOWED", "The request exceeds the upload limit.");
  }

  const idempotencyKey = request.headers.get("idempotency-key")?.trim();
  if (!idempotencyKey || !/^[a-zA-Z0-9._:-]{16,128}$/.test(idempotencyKey)) {
    throw new HttpError(400, "IDEMPOTENCY_KEY_REQUIRED", "A valid Idempotency-Key header is required.");
  }

  const form = await request.formData();
  const file = form.get("file");
  if (!(file instanceof File)) throw new HttpError(400, "DOCUMENT_REQUIRED", "A file field is required.");
  const validated = await validateDocument(file, maxBytes);

  const legalEntityRaw = form.get("legalEntityId");
  const legalEntityId = typeof legalEntityRaw === "string" && legalEntityRaw ? assertUuid(legalEntityRaw) : null;
  const typeRaw = form.get("documentType");
  const acceptedTypes = new Set(["unclassified", "invoice", "receipt", "bank_statement", "payroll_support", "contract", "other"]);
  const documentType = typeof typeRaw === "string" && acceptedTypes.has(typeRaw) ? typeRaw : "unclassified";
  const requestHash = await hashRequest({
    fileHash: validated.sha256,
    legalEntityId,
    documentType
  });
  const db = getDb(env);

  const existing = await db.begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permission = await tx.unsafe("SELECT platform.has_permission('document.create') AS allowed");
    if (permission[0]?.allowed !== true) throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to upload documents.");

    if (legalEntityId) {
      const entity = await tx.unsafe(
        "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid",
        [organizationId, legalEntityId]
      );
      if (!entity.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The legal entity was not found in this organization.");
    }

    const rows = await tx.unsafe(
      "SELECT request_hash,resource_id FROM security.idempotency_records WHERE organization_id=$1::uuid AND actor_user_id=$2::uuid AND scope_key='document.upload' AND idempotency_key=$3",
      [organizationId, ctx.user_id, idempotencyKey]
    );
    return rows[0] ?? null;
  });

  if (existing) {
    if (String(existing.request_hash).trim() !== requestHash) {
      throw new HttpError(409, "IDEMPOTENCY_KEY_REUSED", "The Idempotency-Key was already used for a different document.");
    }
    return json({ documentId: existing.resource_id, status: "quarantined", idempotentReplay: true });
  }

  const documentId = crypto.randomUUID();
  const storageKey = "tenant/" + organizationId + "/documents/" + documentId + "/" + validated.sha256 + "." + validated.extension;

  await env.DOCUMENTS.put(storageKey, validated.bytes, {
    httpMetadata: { contentType: validated.mimeType, cacheControl: "private, no-store" },
    customMetadata: { organizationId, sha256: validated.sha256, scanStatus: "pending", uploadedBy: auth.subject }
  });

  let replay: string | null = null;
  try {
    await db.begin(async (tx) => {
      const contextRows = await tx.unsafe(
        "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
        [organizationId, auth.subject]
      );
      const ctx = contextRows[0];
      if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
      const permission = await tx.unsafe("SELECT platform.has_permission('document.create') AS allowed");
      if (permission[0]?.allowed !== true) throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to upload documents.");

      const reservation = await tx.unsafe(
        "INSERT INTO security.idempotency_records (organization_id,actor_user_id,scope_key,idempotency_key,request_hash,resource_type,resource_id,response_status) VALUES ($1::uuid,$2::uuid,'document.upload',$3,$4,'document',$5::uuid,201) ON CONFLICT (organization_id,scope_key,idempotency_key) DO NOTHING RETURNING id",
        [organizationId, ctx.user_id, idempotencyKey, requestHash, documentId]
      );

      if (!reservation.length) {
        const prior = await tx.unsafe(
          "SELECT actor_user_id,request_hash,resource_id FROM security.idempotency_records WHERE organization_id=$1::uuid AND scope_key='document.upload' AND idempotency_key=$2",
          [organizationId, idempotencyKey]
        );
        const priorRow = prior[0];
        if (!priorRow || String(priorRow.actor_user_id) !== String(ctx.user_id) || String(priorRow.request_hash).trim() !== requestHash || !priorRow.resource_id) {
          throw new HttpError(409, "IDEMPOTENCY_KEY_REUSED", "The Idempotency-Key conflicts with another request.");
        }
        replay = String(priorRow.resource_id);
        return;
      }

      await tx.unsafe(
        "INSERT INTO documents.documents (id,organization_id,legal_entity_id,document_type,source_type,storage_key,mime_type,file_size_bytes,sha256,received_at,document_date,status,uploaded_by_participant_id,metadata,created_at) VALUES ($1::uuid,$2::uuid,$3::uuid,$4,'participant_upload',$5,$6,$7,$8,now(),NULL,'quarantined',NULL,$9::jsonb,now())",
        [documentId, organizationId, legalEntityId, documentType, storageKey, validated.mimeType, validated.bytes.length, validated.sha256,
          JSON.stringify({ originalFilename: validated.safeName, scanStatus: "pending", uploadedByUserId: ctx.user_id })]
      );

      await tx.unsafe(
        "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,after_hash,trace_id,metadata) VALUES ($1::uuid,'user',$2,'document.uploaded_to_quarantine','document',$3::uuid,$4,$5::uuid,$6::jsonb)",
        [organizationId, String(ctx.user_id), documentId, validated.sha256, traceId,
          JSON.stringify({ storageKey, mimeType: validated.mimeType, byteLength: validated.bytes.length })]
      );

      await tx.unsafe(
        "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) VALUES ($1::uuid,'document',$2::uuid,'document.scan.requested',$3::jsonb,now(),0)",
        [organizationId, documentId, JSON.stringify({ documentId, storageKey, sha256: validated.sha256, mimeType: validated.mimeType })]
      );

      await tx.unsafe(
        "INSERT INTO security.events (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata) VALUES ($1::uuid,'user',$2,'DOCUMENT_UPLOADED','INFO','SUCCESS',$3,$4::uuid,$5::jsonb)",
        [organizationId, String(ctx.user_id), documentId, traceId, JSON.stringify({ sha256: validated.sha256, status: "quarantined" })]
      );
    });
  } catch (error) {
    await env.DOCUMENTS.delete(storageKey);
    throw error;
  }

  if (replay) {
    await env.DOCUMENTS.delete(storageKey);
    return json({ documentId: replay, status: "quarantined", idempotentReplay: true });
  }

  return json({
    documentId,
    status: "quarantined",
    sha256: validated.sha256,
    mimeType: validated.mimeType,
    byteLength: validated.bytes.length,
    message: "The document is in quarantine and is not yet accepted for accounting."
  }, 201);
}

async function route(request: Request, env: Env, traceId: string): Promise<Response> {
  const origin = request.headers.get("origin");
  if (request.method === "OPTIONS") {
    if (!origin || !allowedOrigins(env).has(origin)) {
      throw new HttpError(403, "CORS_ORIGIN_DENIED", "Origin is not allowed.");
    }
    return new Response(null, { status: 204 });
  }
  if (origin && !allowedOrigins(env).has(origin)) {
    throw new HttpError(403, "CORS_ORIGIN_DENIED", "Origin is not allowed.");
  }

  const url = new URL(request.url);
  if (request.method === "GET" && url.pathname === "/health/live") {
    return json({ status: "live", traceId });
  }
  if (request.method === "GET" && url.pathname === "/health/ready") {
    await getDb(env).unsafe("SELECT 1 AS ready");
    return json({ status: "ready", dependencies: { database: "reachable" }, traceId });
  }
  if (request.method === "GET" && url.pathname === "/api/v1/me") return getMemberships(request, env);

  const entityMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/legal-entities$/);
  if (request.method === "GET" && entityMatch) return listLegalEntities(request, env, entityMatch[1]!);

  const documentsListMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/documents$"));
  if (request.method === "GET" && documentsListMatch) return listDocuments(request, env, documentsListMatch[1]!, traceId);

  const documentDetailMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/documents/([^/]+)$"));
  if (request.method === "GET" && documentDetailMatch) return getDocument(request, env, documentDetailMatch[1]!, documentDetailMatch[2]!, traceId);

  const uploadMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/documents$/);
  if (request.method === "POST" && uploadMatch) return uploadDocument(request, env, uploadMatch[1]!, traceId);

  throw new HttpError(404, "ROUTE_NOT_FOUND", "The requested route does not exist.");
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const suppliedTrace = request.headers.get("x-request-id");
    const traceId = suppliedTrace && /^[0-9a-f-]{36}$/i.test(suppliedTrace) ? suppliedTrace : crypto.randomUUID();
    let response: Response;
    try {
      response = await route(request, env, traceId);
    } catch (error) {
      response = errorResponse(error, traceId);
    }
    return withSecurityHeaders(response, request, env);
  }
};
