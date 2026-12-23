import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { errorResponse, HttpError } from "./errors";
import { parseDocumentListQuery } from "./document-query";
import { parseExternalDocumentReference } from "./external-document-reference";
import type { Env } from "./types";

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}

function allowedOrigins(env: Env): Set<string> {
  return new Set((env.CORS_ORIGINS ?? "").split(",").map((value) => value.trim()).filter(Boolean));
}

async function hashCanonicalValue(value: unknown): Promise<string> {
  const canonical = JSON.stringify(value);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(canonical));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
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
              received_at,document_date,status,original_filename,created_at,source_provider,storage_mode
         FROM (
           SELECT d.id,d.organization_id,d.legal_entity_id,d.document_type,d.source_type,d.mime_type,
                  d.file_size_bytes,d.sha256,d.received_at,d.document_date,d.status,
                  d.metadata->>'originalFilename' AS original_filename,d.created_at,
                  NULL::text AS source_provider,'platform_storage'::text AS storage_mode,
                  d.metadata->>'uploadedByUserId' AS submitted_by_user_id
             FROM documents.documents d
           UNION ALL
           SELECT r.id,r.organization_id,r.legal_entity_id,r.document_type,
                  'external_reference'::text AS source_type,'application/external-link'::text AS mime_type,
                  0::bigint AS file_size_bytes,NULL::text AS sha256,r.created_at AS received_at,
                  NULL::date AS document_date,r.status,r.display_name AS original_filename,r.created_at,
                  r.source_provider,'customer_managed'::text AS storage_mode,
                  r.submitted_by_user_id::text AS submitted_by_user_id
             FROM documents.external_references r
         ) AS workbench
        WHERE organization_id=$1::uuid
          AND ($2::text IS NULL OR status=$2)
          AND ($3::text IS NULL OR document_type=$3)
          AND ($4::uuid IS NULL OR legal_entity_id=$4::uuid)
          AND ($5::boolean OR submitted_by_user_id=$6::text)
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
    sourceProvider: row.source_provider ?? null,
    storageMode: row.storage_mode,
    mimeType: row.mime_type,
    byteLength: Number(row.file_size_bytes),
    sha256: row.sha256 ? String(row.sha256).trim() : null,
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
              received_at,document_date,status,original_filename,created_at,source_provider,
              storage_mode,source_url,scan_status
         FROM (
           SELECT d.id,d.organization_id,d.legal_entity_id,d.document_type,d.source_type,d.mime_type,
                  d.file_size_bytes,d.sha256,d.received_at,d.document_date,d.status,
                  d.metadata->>'originalFilename' AS original_filename,d.created_at,
                  NULL::text AS source_provider,'platform_storage'::text AS storage_mode,
                  NULL::text AS source_url,'pending'::text AS scan_status,
                  d.metadata->>'uploadedByUserId' AS submitted_by_user_id
             FROM documents.documents d
           UNION ALL
           SELECT r.id,r.organization_id,r.legal_entity_id,r.document_type,
                  'external_reference'::text AS source_type,'application/external-link'::text AS mime_type,
                  0::bigint AS file_size_bytes,NULL::text AS sha256,r.created_at AS received_at,
                  NULL::date AS document_date,r.status,r.display_name AS original_filename,r.created_at,
                  r.source_provider,'customer_managed'::text AS storage_mode,r.source_url,
                  'not_applicable'::text AS scan_status,r.submitted_by_user_id::text AS submitted_by_user_id
             FROM documents.external_references r
         ) AS workbench
        WHERE organization_id=$1::uuid AND id=$2::uuid
          AND ($3::boolean OR submitted_by_user_id=$4::text)`,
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
      sourceProvider: document.source_provider ?? null,
      storageMode: document.storage_mode,
      mimeType: document.mime_type,
      byteLength: Number(document.file_size_bytes),
      sha256: document.sha256 ? String(document.sha256).trim() : null,
      receivedAt: document.received_at,
      documentDate: document.document_date,
      status: document.status,
      originalFilename: document.original_filename ?? null,
      scanStatus: document.scan_status,
      sourceUrl: document.source_url ?? null,
      createdAt: document.created_at
    },
    traceId
  });
}

async function registerDocumentReference(request: Request, env: Env, orgId: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const idempotencyKey = request.headers.get("idempotency-key")?.trim();
  if (!idempotencyKey || !/^[a-zA-Z0-9._:-]{16,128}$/.test(idempotencyKey)) {
    throw new HttpError(400, "IDEMPOTENCY_KEY_REQUIRED", "A valid Idempotency-Key header is required.");
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required.");
  }
  const reference = parseExternalDocumentReference(body);
  const requestHash = await hashCanonicalValue(reference);
  const documentId = crypto.randomUUID();

  const result = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");

    const permission = await tx.unsafe("SELECT platform.has_permission('document.create') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to register document references.");
    }

    if (reference.legalEntityId) {
      const entity = await tx.unsafe(
        "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid",
        [organizationId, reference.legalEntityId]
      );
      if (!entity.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The legal entity was not found in this organization.");
    }

    const existing = await tx.unsafe(
      "SELECT id,request_hash FROM documents.external_references WHERE organization_id=$1::uuid AND submitted_by_user_id=$2::uuid AND idempotency_key=$3",
      [organizationId, ctx.user_id, idempotencyKey]
    );
    if (existing.length) {
      if (String(existing[0]!.request_hash).trim() !== requestHash) {
        throw new HttpError(409, "IDEMPOTENCY_KEY_REUSED", "The Idempotency-Key was already used for a different reference.");
      }
      return { id: existing[0]!.id, replay: true };
    }

    const inserted = await tx.unsafe(
      "INSERT INTO documents.external_references (id,organization_id,legal_entity_id,document_type,source_provider,source_url,display_name,status,submitted_by_user_id,idempotency_key,request_hash) VALUES ($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,$7,'pending_review',$8::uuid,$9,$10) ON CONFLICT (organization_id,submitted_by_user_id,idempotency_key) DO NOTHING RETURNING id",
      [documentId, organizationId, reference.legalEntityId, reference.documentType, reference.sourceProvider,
        reference.sourceUrl, reference.displayName, ctx.user_id, idempotencyKey, requestHash]
    );

    let savedId = inserted[0]?.id;
    let replay = false;
    if (!savedId) {
      const prior = await tx.unsafe(
        "SELECT id,request_hash FROM documents.external_references WHERE organization_id=$1::uuid AND submitted_by_user_id=$2::uuid AND idempotency_key=$3",
        [organizationId, ctx.user_id, idempotencyKey]
      );
      if (!prior.length || String(prior[0]!.request_hash).trim() !== requestHash) {
        throw new HttpError(409, "IDEMPOTENCY_KEY_REUSED", "The Idempotency-Key conflicts with another reference.");
      }
      savedId = prior[0]!.id;
      replay = true;
    }

    if (!replay) {
      await tx.unsafe(
        "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,after_hash,trace_id,metadata) VALUES ($1::uuid,'user',$2,'document.external_reference_registered','document_reference',$3::uuid,$4,$5::uuid,$6::jsonb)",
        [organizationId, String(ctx.user_id), documentId, requestHash, traceId,
          JSON.stringify({ sourceProvider: reference.sourceProvider, documentType: reference.documentType, displayName: reference.displayName })]
      );
      await tx.unsafe(
        "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) VALUES ($1::uuid,'document_reference',$2::uuid,'document.reference.registered',$3::jsonb,now(),0)",
        [organizationId, documentId, JSON.stringify({ documentId, sourceProvider: reference.sourceProvider, documentType: reference.documentType, displayName: reference.displayName })]
      );
      await tx.unsafe(
        "INSERT INTO security.events (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata) VALUES ($1::uuid,'user',$2,'DOCUMENT_REFERENCE_REGISTERED','INFO','SUCCESS',$3,$4::uuid,$5::jsonb)",
        [organizationId, String(ctx.user_id), documentId, traceId,
          JSON.stringify({ sourceProvider: reference.sourceProvider, documentType: reference.documentType })]
      );
    }

    return { id: savedId, replay };
  });

  return json({
    documentId: result.id,
    status: "pending_review",
    sourceType: "external_reference",
    storageMode: "customer_managed",
    sourceProvider: reference.sourceProvider,
    idempotentReplay: result.replay,
    message: "Reference registered. The file remains in your own storage; Accountant OS has not copied or scanned it."
  }, result.replay ? 200 : 201);
}

async function binaryUploadDisabled(): Promise<Response> {
  throw new HttpError(
    410,
    "BINARY_UPLOAD_DISABLED",
    "Binary uploads are disabled while NODALTRA has no document-storage budget. Register a private customer-managed document link instead."
  );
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

  const referenceMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/document-references$/);
  if (request.method === "POST" && referenceMatch) return registerDocumentReference(request, env, referenceMatch[1]!, traceId);

  const uploadMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/documents$/);
  if (request.method === "POST" && uploadMatch) return binaryUploadDisabled();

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
