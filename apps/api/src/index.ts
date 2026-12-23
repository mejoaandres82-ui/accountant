import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { errorResponse, HttpError } from "./errors";
import { validateDocument } from "./document-validation";
import { assertSafeDocumentMimeType, sanitizeDocumentFilename, verifyDocumentPayloadIntegrity } from "./document-storage";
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
  const rows = await getDb(env).begin(async (tx) => {
    await tx.unsafe("SET LOCAL ROLE nodaltra_api_runtime");
    return tx.unsafe("SELECT * FROM platform.list_my_memberships($1)", [auth.subject]);
  });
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
    await tx.unsafe("SET LOCAL ROLE nodaltra_api_runtime");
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

async function uploadDocument(request: Request, env: Env, orgId: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const maxBytes = maxDocumentBytes(env);

  const contentLengthHeader = request.headers.get("content-length");
  if (!contentLengthHeader) throw new HttpError(411, "CONTENT_LENGTH_REQUIRED", "Content-Length is required for document uploads.");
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
  const requestHash = await hashRequest({ fileHash: validated.sha256, legalEntityId, documentType });

  const documentId = crypto.randomUUID();
  const storageObjectId = crypto.randomUUID();
  const storageKey = "tenant/" + organizationId + "/documents/" + documentId + "/" + validated.sha256 + "." + validated.extension;

  const outcome = await getDb(env).begin(async (tx) => {
    await tx.unsafe("SET LOCAL ROLE nodaltra_api_runtime");
    const contexts = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contexts[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");

    const permission = await tx.unsafe("SELECT platform.has_permission('document.create') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to upload documents.");
    }

    if (legalEntityId) {
      const entity = await tx.unsafe(
        "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid",
        [organizationId, legalEntityId]
      );
      if (!entity.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The legal entity was not found in this organization.");
    }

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
      if (!priorRow || String(priorRow.actor_user_id) !== String(ctx.user_id) ||
          String(priorRow.request_hash).trim() !== requestHash || !priorRow.resource_id) {
        throw new HttpError(409, "IDEMPOTENCY_KEY_REUSED", "The Idempotency-Key conflicts with another request.");
      }
      return { documentId: String(priorRow.resource_id), replay: true };
    }

    await tx.unsafe(
      "INSERT INTO documents.documents (id,organization_id,legal_entity_id,document_type,source_type,storage_key,mime_type,file_size_bytes,sha256,received_at,document_date,status,uploaded_by_participant_id,metadata,created_at) VALUES ($1::uuid,$2::uuid,$3::uuid,$4,'participant_upload',$5,$6,$7,$8,now(),NULL,'quarantined',NULL,$9::jsonb,now())",
      [documentId, organizationId, legalEntityId, documentType, storageKey, validated.mimeType, validated.bytes.length, validated.sha256,
        JSON.stringify({ originalFilename: validated.safeName, scanStatus: "pending", uploadedByUserId: ctx.user_id, storageBackend: "postgresql" })]
    );

    await tx.unsafe(
      "INSERT INTO documents.document_storage_objects (id,organization_id,document_id,bucket,object_key,sha256,mime_type,byte_size,encryption_key_ref) VALUES ($1::uuid,$2::uuid,$3::uuid,'postgresql',$4,$5,$6,$7,'provider-managed-at-rest')",
      [storageObjectId, organizationId, documentId, storageKey, validated.sha256, validated.mimeType, validated.bytes.length]
    );

    await tx.unsafe(
      "INSERT INTO documents.document_storage_payloads (organization_id,storage_object_id,content,sha256,byte_size) VALUES ($1::uuid,$2::uuid,$3,$4,$5)",
      [organizationId, storageObjectId, validated.bytes, validated.sha256, validated.bytes.length]
    );

    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,after_hash,trace_id,metadata) VALUES ($1::uuid,'user',$2,'document.uploaded_to_quarantine','document',$3::uuid,$4,$5::uuid,$6::jsonb)",
      [organizationId, String(ctx.user_id), documentId, validated.sha256, traceId,
        JSON.stringify({ storageObjectId, storageBackend: "postgresql", mimeType: validated.mimeType, byteLength: validated.bytes.length })]
    );

    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) VALUES ($1::uuid,'document',$2::uuid,'document.scan.requested',$3::jsonb,now(),0)",
      [organizationId, documentId, JSON.stringify({ documentId, storageObjectId, sha256: validated.sha256, mimeType: validated.mimeType })]
    );

    await tx.unsafe(
      "INSERT INTO security.events (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata) VALUES ($1::uuid,'user',$2,'DOCUMENT_UPLOADED','INFO','SUCCESS',$3,$4::uuid,$5::jsonb)",
      [organizationId, String(ctx.user_id), documentId, traceId,
        JSON.stringify({ sha256: validated.sha256, status: "quarantined", storageBackend: "postgresql" })]
    );

    return { documentId, replay: false };
  });

  if (outcome.replay) {
    return json({ documentId: outcome.documentId, status: "quarantined", idempotentReplay: true });
  }

  return json({
    documentId: outcome.documentId,
    status: "quarantined",
    storageBackend: "postgresql",
    sha256: validated.sha256,
    mimeType: validated.mimeType,
    byteLength: validated.bytes.length,
    message: "The document is stored in the private database payload table, remains in quarantine, and is not yet accepted for accounting."
  }, 201);
}

async function listDocuments(request: Request, env: Env, orgId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const rawLimit = Number(new URL(request.url).searchParams.get("limit") ?? "50");
  const limit = Number.isSafeInteger(rawLimit) ? Math.max(1, Math.min(rawLimit, 100)) : 50;

  const rows = await getDb(env).begin(async (tx) => {
    await tx.unsafe("SET LOCAL ROLE nodaltra_api_runtime");
    const contexts = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contexts[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");

    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('document.read') AS can_read, platform.has_permission('document.read_own') AS can_read_own"
    );
    const canRead = permissions[0]?.can_read === true;
    const canReadOwn = permissions[0]?.can_read_own === true;
    if (!canRead && !canReadOwn) throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to read documents.");

    return tx.unsafe(
      "SELECT id,legal_entity_id,document_type,mime_type,file_size_bytes,sha256,received_at,document_date,status,metadata FROM documents.documents WHERE organization_id=$1::uuid AND ($2::boolean OR metadata->>'uploadedByUserId'=$3::text) ORDER BY received_at DESC,id DESC LIMIT $4",
      [organizationId, canRead, String(ctx.user_id), limit]
    );
  });

  return json({
    organizationId,
    documents: rows.map((row) => ({
      id: row.id,
      legalEntityId: row.legal_entity_id,
      documentType: row.document_type,
      mimeType: row.mime_type,
      byteLength: row.file_size_bytes,
      sha256: String(row.sha256).trim(),
      receivedAt: row.received_at,
      documentDate: row.document_date,
      status: row.status,
      originalFilename: row.metadata?.originalFilename ?? null,
      storageBackend: "postgresql",
      contentUrl: "/api/v1/orgs/" + organizationId + "/documents/" + row.id + "/content"
    }))
  });
}

async function downloadDocument(request: Request, env: Env, orgId: string, documentIdRaw: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const documentId = assertUuid(documentIdRaw);

  const row = await getDb(env).begin(async (tx) => {
    await tx.unsafe("SET LOCAL ROLE nodaltra_api_runtime");
    const contexts = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contexts[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");

    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('document.read') AS can_read, platform.has_permission('document.read_own') AS can_read_own"
    );
    const canRead = permissions[0]?.can_read === true;
    const canReadOwn = permissions[0]?.can_read_own === true;
    if (!canRead && !canReadOwn) throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to read documents.");

    const rows = await tx.unsafe(
      "SELECT d.id,d.mime_type,d.file_size_bytes,d.sha256 AS document_sha256,d.status,d.metadata,p.content,p.sha256 AS payload_sha256,p.byte_size FROM documents.documents d JOIN documents.document_storage_objects o ON o.organization_id=d.organization_id AND o.document_id=d.id JOIN documents.document_storage_payloads p ON p.organization_id=o.organization_id AND p.storage_object_id=o.id WHERE d.organization_id=$1::uuid AND d.id=$2::uuid AND ($3::boolean OR d.metadata->>'uploadedByUserId'=$4::text)",
      [organizationId, documentId, canRead, String(ctx.user_id)]
    );
    return rows[0] ?? null;
  });

  if (!row) throw new HttpError(404, "DOCUMENT_NOT_FOUND", "The document was not found or is not available to this user.");
  const content = row.content instanceof Uint8Array ? row.content : new Uint8Array(row.content);
  const payloadHash = String(row.payload_sha256).trim().toLowerCase();
  const documentHash = String(row.document_sha256).trim().toLowerCase();
  const expectedSize = Number(row.byte_size);
  if (payloadHash !== documentHash ||
      !await verifyDocumentPayloadIntegrity(content, payloadHash, expectedSize) ||
      expectedSize !== Number(row.file_size_bytes)) {
    throw new HttpError(500, "DOCUMENT_INTEGRITY_FAILURE", "The stored document failed its size or SHA-256 integrity check.");
  }

  const mimeType = assertSafeDocumentMimeType(String(row.mime_type));
  const filename = sanitizeDocumentFilename(
    String(row.metadata?.originalFilename ?? ""),
    "document-" + documentId
  );
  const headers = new Headers({
    "Content-Type": mimeType,
    "Content-Length": String(content.byteLength),
    "Content-Disposition": "attachment; filename=\"" + filename + "\"",
    "Cache-Control": "private, no-store",
    "X-Document-Status": String(row.status),
    "X-Document-SHA256": payloadHash,
    "X-Content-Type-Options": "nosniff"
  });
  return new Response(content, { status: 200, headers });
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
    await getDb(env).begin(async (tx) => {
      await tx.unsafe("SET LOCAL ROLE nodaltra_api_runtime");
      await tx.unsafe("SELECT 1 AS ready");
    });
    return json({ status: "ready", dependencies: { database: "reachable" }, traceId });
  }
  if (request.method === "GET" && url.pathname === "/api/v1/me") return getMemberships(request, env);

  const entityMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/legal-entities$/);
  if (request.method === "GET" && entityMatch) return listLegalEntities(request, env, entityMatch[1]!);

  const contentMatch = url.pathname.match(/^\\/api\\/v1\\/orgs\\/([^/]+)\\/documents\\/([^/]+)\\/content$/);
  if (request.method === "GET" && contentMatch) {
    return downloadDocument(request, env, contentMatch[1]!, contentMatch[2]!);
  }

  const documentsMatch = url.pathname.match(/^\\/api\\/v1\\/orgs\\/([^/]+)\\/documents$/);
  if (request.method === "GET" && documentsMatch) return listDocuments(request, env, documentsMatch[1]!);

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
