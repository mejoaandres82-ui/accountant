import { createAccountingProposal, listAccountingProposals, reviewAccountingProposal, resubmitAccountingProposal } from "./accounting-proposal-api";
import { createBankAccount, getBankStatementBatch, importBankStatementCsv, listBankAccounts, reviewReconciliationMatch, setBankAccountLedgerMapping, verifyBankAccount } from "./bank-statement-import-api";
import { ingestBankFeedWebhook, listBankFeedConnections, registerBankFeedConnection, revokeBankFeedConnection } from "./bank-feed-ingestion";
import { createSyncfySession, discoverSyncfyCredential, listSyncfyProviderAccounts, mapSyncfyProviderAccount, processPendingSyncfyWebhooks, receiveSyncfyWebhook, revokeSyncfyCredential } from "./syncfy-bank-feed";
import { previewBankReconciliation } from "./bank-reconciliation-api";
import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { errorResponse, HttpError } from "./errors";
import { parseDocumentListQuery } from "./document-query";
import { parseExternalDocumentReference } from "./external-document-reference";
import {
  CLIENT_ONBOARDING_TASKS,
  createClientInvitationToken,
  hashClientInvitationToken,
  parseClientInvitation,
  parseClientTaskDecision
} from "./client-workflow";
import {
  createNodaltraAgroConnection,
  ingestNodaltraAgroEvent,
  listNodaltraAgroConnections,
  revokeNodaltraAgroConnection,
  verifyNodaltraAgroConnectionToken
} from "./nodaltra-agro-api";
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
    headers.set("Access-Control-Allow-Methods", "GET,POST,PATCH,OPTIONS");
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
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('legal_entity.read') AS can_read_all, platform.has_permission('legal_entity.read_own') AS can_read_own"
    );
    const canReadAll = permissions[0]?.can_read_all === true;
    const canReadOwn = permissions[0]?.can_read_own === true;
    if (!canReadAll && !canReadOwn) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to view legal entities.");
    }
    const scopes = ctx.scopes && typeof ctx.scopes === "object" ? ctx.scopes as Record<string, unknown> : {};
    const allowedEntityIds = Array.isArray(scopes.legalEntityIds)
      ? scopes.legalEntityIds.filter((value): value is string => typeof value === "string" && /^[0-9a-f-]{36}$/i.test(value))
      : [];
    if (!canReadAll && allowedEntityIds.length === 0) return [];
    return tx.unsafe(
      "SELECT id,legal_name,rfc,entity_type,tax_regime_code,tax_postal_code,country_code,functional_currency,accounting_framework,status,effective_from,effective_to FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND ($2::boolean OR id=ANY($3::uuid[])) ORDER BY legal_name",
      [organizationId, canReadAll, allowedEntityIds]
    );
  });
  return json({ organizationId, legalEntities: entities });
}


async function createClientInvitation(request: Request, env: Env, orgId: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  let body: unknown;
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required."); }
  const input = parseClientInvitation(body);
  const invitationToken = createClientInvitationToken();
  const tokenHash = await hashClientInvitationToken(invitationToken);
  const invitationId = crypto.randomUUID();
  const dueAt = new Date(Date.now() + 14 * 24 * 60 * 60 * 1000).toISOString();
  const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();

  await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permission = await tx.unsafe("SELECT platform.has_permission('client.invite') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Only authorized practice staff can invite a client.");
    }
    const entity = await tx.unsafe(
      "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid AND status='active'",
      [organizationId, input.legalEntityId]
    );
    if (!entity.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The active legal entity was not found in this organization.");

    await tx.unsafe(
      "INSERT INTO practice.client_access_invitations (id,organization_id,legal_entity_id,email,token_hash,status,expires_at,created_by) VALUES ($1::uuid,$2::uuid,$3::uuid,$4::citext,$5,'pending',$6::timestamptz,$7::uuid)",
      [invitationId, organizationId, input.legalEntityId, input.email, tokenHash, expiresAt, ctx.user_id]
    );
    for (const task of CLIENT_ONBOARDING_TASKS) {
      await tx.unsafe(
        "INSERT INTO practice.client_request_tasks (organization_id,invitation_id,legal_entity_id,task_key,title,description,document_type,status,due_at,created_by) VALUES ($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,$7,'requested',$8::timestamptz,$9::uuid)",
        [organizationId, invitationId, input.legalEntityId, task.taskKey, task.title, task.description, task.documentType, dueAt, ctx.user_id]
      );
    }
    const metadata = JSON.stringify({
      legalEntityId: input.legalEntityId,
      checklistCount: CLIENT_ONBOARDING_TASKS.length,
      expiresAt
    });
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,after_hash,trace_id,metadata) VALUES ($1::uuid,'user',$2,'client.invitation_created','client_invitation',$3::uuid,$4,$5::uuid,$6::jsonb)",
      [organizationId, String(ctx.user_id), invitationId, tokenHash, traceId, metadata]
    );
    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) VALUES ($1::uuid,'client_invitation',$2::uuid,'client.invitation.created',$3::jsonb,now(),0)",
      [organizationId, invitationId, JSON.stringify({ invitationId, recipientEmail: input.email, legalEntityId: input.legalEntityId, expiresAt })]
    );
    await tx.unsafe(
      "INSERT INTO security.events (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata) VALUES ($1::uuid,'user',$2,'CLIENT_INVITATION_CREATED','INFO','SUCCESS',$3,$4::uuid,$5::jsonb)",
      [organizationId, String(ctx.user_id), invitationId, traceId, JSON.stringify({ legalEntityId: input.legalEntityId, checklistCount: CLIENT_ONBOARDING_TASKS.length })]
    );
  });

  return json({
    invitationId,
    invitationToken,
    email: input.email,
    expiresAt,
    checklistCount: CLIENT_ONBOARDING_TASKS.length,
    delivery: "copy_link_or_whatsapp",
    message: "Invitation created. Share the one-time link with the invited email address; the token is not stored in plaintext."
  }, 201);
}

async function acceptClientInvitation(request: Request, env: Env, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  if (!auth.email || !auth.emailVerified) {
    throw new HttpError(403, "VERIFIED_EMAIL_REQUIRED", "Sign in with the exact email address from the invitation and verify that email with your identity provider.");
  }
  let body: unknown;
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required."); }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw new HttpError(400, "INVALID_INVITATION_TOKEN", "A valid invitation token is required.");
  }
  const token = (body as Record<string, unknown>).token;
  if (typeof token !== "string") throw new HttpError(400, "INVALID_INVITATION_TOKEN", "A valid invitation token is required.");
  const tokenHash = await hashClientInvitationToken(token);
  const rows = await getDb(env).unsafe(
    "SELECT * FROM platform.accept_client_invitation($1,$2,$3,$4,$5::uuid)",
    [tokenHash, auth.subject, auth.email, auth.displayName ?? auth.email, traceId]
  );
  const accepted = rows[0];
  if (!accepted) throw new HttpError(403, "INVITATION_NOT_ACCEPTED", "The invitation could not be accepted.");
  return json({
    accepted: true,
    organizationId: accepted.organization_id,
    legalEntityId: accepted.legal_entity_id,
    organizationName: accepted.organization_name,
    message: "Your secure client access is active."
  }, 200);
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
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required."); }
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

    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('document.create') AS can_create, platform.has_permission('client.task.manage') AS can_manage_tasks, platform.has_permission('client.task.read_own') AS is_client"
    );
    if (permissions[0]?.can_create !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to register document references.");
    }
    const isClient = permissions[0]?.is_client === true;
    const canManageTasks = permissions[0]?.can_manage_tasks === true;
    if (isClient && !reference.taskId) {
      throw new HttpError(400, "CLIENT_TASK_REQUIRED", "Choose one of the requested checklist items before submitting a document.");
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

    let linkedTask: Record<string, unknown> | null = null;
    if (reference.taskId) {
      const taskRows = await tx.unsafe(
        "SELECT id,legal_entity_id,document_type,status,assigned_client_user_id,document_reference_id FROM practice.client_request_tasks WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
        [organizationId, reference.taskId]
      );
      linkedTask = taskRows[0] ?? null;
      if (!linkedTask) throw new HttpError(404, "CLIENT_TASK_NOT_FOUND", "The requested checklist item was not found.");
      if (!canManageTasks && String(linkedTask.assigned_client_user_id) !== String(ctx.user_id)) {
        throw new HttpError(403, "CLIENT_TASK_FORBIDDEN", "You can only submit documents for tasks assigned to your account.");
      }
      if (String(linkedTask.legal_entity_id) !== String(reference.legalEntityId)) {
        throw new HttpError(403, "CLIENT_TASK_ENTITY_MISMATCH", "The selected legal entity does not match this checklist item.");
      }
      if (String(linkedTask.document_type) !== reference.documentType) {
        throw new HttpError(400, "CLIENT_TASK_DOCUMENT_TYPE_MISMATCH", "Choose the document type requested by this checklist item.");
      }
      if (linkedTask.status !== "requested" && linkedTask.status !== "needs_correction") {
        throw new HttpError(409, "CLIENT_TASK_NOT_SUBMITTABLE", "This checklist item is not waiting for a document.");
      }
    }

    if (reference.legalEntityId) {
      const entity = await tx.unsafe(
        "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid",
        [organizationId, reference.legalEntityId]
      );
      if (!entity.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The legal entity was not found in this organization.");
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
      if (linkedTask) {
        await tx.unsafe(
          "UPDATE practice.client_request_tasks SET status='submitted',document_reference_id=$3::uuid,submitted_at=now(),updated_at=now(),response_note=NULL,reviewed_at=NULL,reviewed_by=NULL WHERE organization_id=$1::uuid AND id=$2::uuid",
          [organizationId, reference.taskId, savedId]
        );
      }
      await tx.unsafe(
        "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,after_hash,trace_id,metadata) VALUES ($1::uuid,'user',$2,'document.external_reference_registered','document_reference',$3::uuid,$4,$5::uuid,$6::jsonb)",
        [organizationId, String(ctx.user_id), savedId, requestHash, traceId,
          JSON.stringify({ sourceProvider: reference.sourceProvider, documentType: reference.documentType, displayName: reference.displayName, taskId: reference.taskId })]
      );
      await tx.unsafe(
        "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) VALUES ($1::uuid,'document_reference',$2::uuid,'document.reference.registered',$3::jsonb,now(),0)",
        [organizationId, savedId, JSON.stringify({ documentId: savedId, sourceProvider: reference.sourceProvider, documentType: reference.documentType, displayName: reference.displayName, taskId: reference.taskId })]
      );
      await tx.unsafe(
        "INSERT INTO security.events (organization_id,actor_type,actor_id,event_type,severity,outcome,object_ref,trace_id,metadata) VALUES ($1::uuid,'user',$2,'DOCUMENT_REFERENCE_REGISTERED','INFO','SUCCESS',$3,$4::uuid,$5::jsonb)",
        [organizationId, String(ctx.user_id), savedId, traceId,
          JSON.stringify({ sourceProvider: reference.sourceProvider, documentType: reference.documentType, taskId: reference.taskId })]
      );
    }

    return { id: savedId, replay };
  });

  return json({
    documentId: result.id,
    taskId: reference.taskId,
    status: "pending_review",
    sourceType: "external_reference",
    storageMode: "customer_managed",
    sourceProvider: reference.sourceProvider,
    idempotentReplay: result.replay,
    message: "Reference registered. The file remains in your own storage; Accountant OS has not copied or scanned it."
  }, result.replay ? 200 : 201);
}

async function listClientTasks(request: Request, env: Env, orgId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const rows = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permissions = await tx.unsafe(
      "SELECT platform.has_permission('client.task.manage') AS can_manage, platform.has_permission('client.task.read_own') AS can_read_own"
    );
    const canManage = permissions[0]?.can_manage === true;
    if (!canManage && permissions[0]?.can_read_own !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to view client checklist items.");
    }
    return tx.unsafe(
      "SELECT t.id,t.legal_entity_id,t.task_key,t.title,t.description,t.document_type,t.status,t.document_reference_id,t.due_at,t.submitted_at,t.reviewed_at,t.response_note,t.created_at,i.email::text AS client_email FROM practice.client_request_tasks t JOIN practice.client_access_invitations i ON i.organization_id=t.organization_id AND i.id=t.invitation_id WHERE t.organization_id=$1::uuid AND ($2::boolean OR t.assigned_client_user_id=$3::uuid) ORDER BY CASE WHEN t.status='needs_correction' THEN 0 WHEN t.status='submitted' THEN 1 WHEN t.status='requested' THEN 2 WHEN t.status='accepted' THEN 3 ELSE 4 END,t.due_at NULLS LAST,t.created_at",
      [organizationId, canManage, ctx.user_id]
    );
  });
  return json({ organizationId, tasks: rows });
}

async function reviewClientTask(request: Request, env: Env, orgId: string, taskIdRaw: string, traceId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const taskId = assertUuid(taskIdRaw);
  let body: unknown;
  try { body = await request.json(); }
  catch { throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required."); }
  const decision = parseClientTaskDecision(body);
  const updated = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permission = await tx.unsafe("SELECT platform.has_permission('client.task.manage') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Only authorized practice staff can review client checklist items.");
    }
    const rows = await tx.unsafe(
      "SELECT id,status FROM practice.client_request_tasks WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
      [organizationId, taskId]
    );
    const task = rows[0];
    if (!task) throw new HttpError(404, "CLIENT_TASK_NOT_FOUND", "The checklist item was not found.");
    if (task.status !== "submitted" && task.status !== "needs_correction") {
      throw new HttpError(409, "CLIENT_TASK_NOT_READY_FOR_REVIEW", "Only submitted checklist items can be reviewed.");
    }
    const status = decision.decision === "accept" ? "accepted" : "needs_correction";
    const result = await tx.unsafe(
      "UPDATE practice.client_request_tasks SET status=$3,reviewed_at=now(),reviewed_by=$4::uuid,response_note=$5,updated_at=now() WHERE organization_id=$1::uuid AND id=$2::uuid RETURNING id,status,reviewed_at,response_note",
      [organizationId, taskId, status, ctx.user_id, decision.note]
    );
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) VALUES ($1::uuid,'user',$2,$3,'client_request_task',$4::uuid,$5::uuid,$6::jsonb)",
      [organizationId, String(ctx.user_id), decision.decision === "accept" ? "client.task.accepted" : "client.task.correction_requested", taskId, traceId, JSON.stringify({ status, note: decision.note })]
    );
    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) VALUES ($1::uuid,'client_request_task',$2::uuid,$3,$4::jsonb,now(),0)",
      [organizationId, taskId, decision.decision === "accept" ? "client.task.accepted" : "client.task.correction_requested", JSON.stringify({ taskId, status, note: decision.note })]
    );
    return result[0];
  });
  return json({ task: updated });
}

async function binaryUploadDisabled(): Promise<Response> {
  throw new HttpError(
    410,
    "BINARY_UPLOAD_DISABLED",
    "Binary uploads are disabled while NODALTRA has no document-storage budget. Register a private customer-managed document link instead."
  );
}


async function listInAppNotifications(request: Request, env: Env, orgId: string): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const url = new URL(request.url);
  const requestedLimit = Number.parseInt(url.searchParams.get("limit") ?? "30", 10);
  const limit = Number.isFinite(requestedLimit) ? Math.min(100, Math.max(1, requestedLimit)) : 30;
  const unreadOnly = url.searchParams.get("unreadOnly") === "true";

  const result = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permission = await tx.unsafe("SELECT platform.has_permission('notification.read_own') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to view in-app notifications.");
    }
    const notifications = await tx.unsafe(
      "SELECT id,notification_type,title,body,priority,resource_type,resource_id,created_at,read_at,metadata FROM practice.in_app_notifications WHERE organization_id=$1::uuid AND recipient_user_id=$2::uuid AND ($3::boolean=false OR read_at IS NULL) ORDER BY created_at DESC,id DESC LIMIT $4",
      [organizationId, ctx.user_id, unreadOnly, limit]
    );
    const unreadRows = await tx.unsafe(
      "SELECT count(*)::integer AS unread_count FROM practice.in_app_notifications WHERE organization_id=$1::uuid AND recipient_user_id=$2::uuid AND read_at IS NULL",
      [organizationId, ctx.user_id]
    );
    return { notifications, unreadCount: Number(unreadRows[0]?.unread_count ?? 0) };
  });
  return json({ organizationId, notifications: result.notifications, unreadCount: result.unreadCount });
}

async function markInAppNotificationRead(
  request: Request,
  env: Env,
  orgId: string,
  notificationIdRaw: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const notificationId = assertUuid(notificationIdRaw);
  const updated = await getDb(env).begin(async (tx) => {
    const contextRows = await tx.unsafe(
      "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
      [organizationId, auth.subject]
    );
    const ctx = contextRows[0];
    if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active membership is required.");
    const permission = await tx.unsafe("SELECT platform.has_permission('notification.update_own') AS allowed");
    if (permission[0]?.allowed !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "You are not authorized to update notifications.");
    }
    const rows = await tx.unsafe(
      "UPDATE practice.in_app_notifications SET read_at=COALESCE(read_at,now()) WHERE organization_id=$1::uuid AND recipient_user_id=$2::uuid AND id=$3::uuid RETURNING id,read_at",
      [organizationId, ctx.user_id, notificationId]
    );
    if (!rows.length) throw new HttpError(404, "NOTIFICATION_NOT_FOUND", "The notification was not found.");
    return rows[0];
  });
  return json({ notification: updated });
}

async function dispatchScheduledNotifications(env: Env): Promise<void> {
  const rows = await getDb(env).unsafe(
    "SELECT * FROM platform.dispatch_due_client_notifications($1::integer)",
    [250]
  );
  const counts = (rows[0] ?? {}) as {
    client_notifications_created?: number | string;
    staff_escalations_created?: number | string;
    review_reminders_created?: number | string;
  };
  // Log counts only. No customer names, emails, task titles or document URLs are logged.
  console.log("client_notification_dispatch", JSON.stringify({
    clientNotificationsCreated: Number(counts.client_notifications_created ?? 0),
    staffEscalationsCreated: Number(counts.staff_escalations_created ?? 0),
    reviewRemindersCreated: Number(counts.review_reminders_created ?? 0)
  }));
}

interface ScheduledExecutionContext {
  waitUntil(promise: Promise<unknown>): void;
}

interface ScheduledInvocation {
  cron: string;
  scheduledTime: number;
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
  if (request.method === "GET" && url.pathname === "/api/v1/integrations/nodaltra-agro/status") {
    return verifyNodaltraAgroConnectionToken(request, env, traceId);
  }

  if (request.method === "POST" && url.pathname === "/api/v1/integrations/nodaltra-agro/events") {
    return ingestNodaltraAgroEvent(request, env, traceId);
  }

  const agroIntegrationMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/integrations\/nodaltra-agro$/);
  if (request.method === "GET" && agroIntegrationMatch) {
    return listNodaltraAgroConnections(request, env, agroIntegrationMatch[1]!);
  }
  if (request.method === "POST" && agroIntegrationMatch) {
    return createNodaltraAgroConnection(request, env, agroIntegrationMatch[1]!, traceId);
  }

  const agroIntegrationRevokeMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/integrations\/nodaltra-agro\/revoke$/);
  if (request.method === "POST" && agroIntegrationRevokeMatch) {
    return revokeNodaltraAgroConnection(request, env, agroIntegrationRevokeMatch[1]!, traceId);
  }


  if (request.method === "POST" && url.pathname === "/api/v1/client-invitations/accept") {
    return acceptClientInvitation(request, env, traceId);
  }

  const invitationMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/client-invitations$/);
  if (request.method === "POST" && invitationMatch) {
    return createClientInvitation(request, env, invitationMatch[1]!, traceId);
  }

  const notificationsMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/notifications$/);
  if (request.method === "GET" && notificationsMatch) {
    return listInAppNotifications(request, env, notificationsMatch[1]!);
  }

  const notificationReadMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/notifications\/([^/]+)\/read$/);
  if (request.method === "PATCH" && notificationReadMatch) {
    return markInAppNotificationRead(request, env, notificationReadMatch[1]!, notificationReadMatch[2]!);
  }

  const tasksListMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/client-tasks$/);
  if (request.method === "GET" && tasksListMatch) {
    return listClientTasks(request, env, tasksListMatch[1]!);
  }

  const taskReviewMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/client-tasks\/([^/]+)$/);
  if (request.method === "PATCH" && taskReviewMatch) {
    return reviewClientTask(request, env, taskReviewMatch[1]!, taskReviewMatch[2]!, traceId);
  }

  const reconciliationMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/bank-reconciliation\/preview$/);
  if (request.method === "POST" && reconciliationMatch) {
    return previewBankReconciliation(request, env, reconciliationMatch[1]!);
  }

  const syncfyWebhookMatch = url.pathname.match(new RegExp("^/api/v1/integrations/syncfy/webhook/([^/]+)$"));
  if (request.method === "POST" && syncfyWebhookMatch) {
    return receiveSyncfyWebhook(request, env, syncfyWebhookMatch[1]!);
  }

  const syncfySessionMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/syncfy/session$"));
  if (request.method === "POST" && syncfySessionMatch) {
    return createSyncfySession(request, env, syncfySessionMatch[1]!);
  }

  const syncfyRevokeMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/syncfy/credentials/([^/]+)/revoke$"));
  if (request.method === "POST" && syncfyRevokeMatch) {
    return revokeSyncfyCredential(request, env, syncfyRevokeMatch[1]!, syncfyRevokeMatch[2]!, traceId);
  }

  const syncfyDiscoverMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/syncfy/credentials/([^/]+)/discover$"));
  if (request.method === "POST" && syncfyDiscoverMatch) {
    return discoverSyncfyCredential(request, env, syncfyDiscoverMatch[1]!, syncfyDiscoverMatch[2]!);
  }

  const syncfyAccountsMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/syncfy/accounts$"));
  if (request.method === "GET" && syncfyAccountsMatch) {
    return listSyncfyProviderAccounts(request, env, syncfyAccountsMatch[1]!);
  }

  const syncfyMapMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/syncfy/accounts/map$"));
  if (request.method === "POST" && syncfyMapMatch) {
    return mapSyncfyProviderAccount(request, env, syncfyMapMatch[1]!, traceId);
  }

  const bankFeedWebhookMatch = url.pathname.match(new RegExp("^/api/v1/integrations/bank-feeds/([^/]+)/events$"));
  if (request.method === "POST" && bankFeedWebhookMatch) {
    return ingestBankFeedWebhook(request, env, bankFeedWebhookMatch[1]!);
  }

  const bankFeedConnectionsRouteMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/bank-feed-connections$"));
  if (request.method === "GET" && bankFeedConnectionsRouteMatch) {
    return listBankFeedConnections(request, env, bankFeedConnectionsRouteMatch[1]!);
  }
  if (request.method === "POST" && bankFeedConnectionsRouteMatch) {
    return registerBankFeedConnection(request, env, bankFeedConnectionsRouteMatch[1]!, traceId);
  }
  const bankFeedRevokeMatch = url.pathname.match(new RegExp("^/api/v1/orgs/([^/]+)/treasury/bank-feed-connections/([^/]+)/revoke$"));
  if (request.method === "POST" && bankFeedRevokeMatch) {
    return revokeBankFeedConnection(request, env, bankFeedRevokeMatch[1]!, bankFeedRevokeMatch[2]!, traceId);
  }

  const bankAccountsRouteMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/treasury\/bank-accounts$/);
  if (request.method === "GET" && bankAccountsRouteMatch) {
    return listBankAccounts(request, env, bankAccountsRouteMatch[1]!);
  }

  if (request.method === "POST" && bankAccountsRouteMatch) {
    return createBankAccount(request, env, bankAccountsRouteMatch[1]!, traceId);
  }

  const bankAccountVerifyMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/treasury\/bank-accounts\/([^/]+)\/verify$/);
  if (request.method === "POST" && bankAccountVerifyMatch) {
    return verifyBankAccount(request, env, bankAccountVerifyMatch[1]!, bankAccountVerifyMatch[2]!, traceId);
  }

  const bankAccountMappingMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/treasury\/bank-accounts\/([^/]+)\/ledger-mapping$/);
  if (request.method === "POST" && bankAccountMappingMatch) {
    return setBankAccountLedgerMapping(request, env, bankAccountMappingMatch[1]!, bankAccountMappingMatch[2]!, traceId);
  }

  const bankStatementImportMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/treasury\/bank-statements\/import-csv$/);
  if (request.method === "POST" && bankStatementImportMatch) {
    return importBankStatementCsv(request, env, bankStatementImportMatch[1]!, traceId);
  }

  const bankStatementDetailMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/treasury\/bank-statements\/([^/]+)$/);
  if (request.method === "GET" && bankStatementDetailMatch) {
    return getBankStatementBatch(request, env, bankStatementDetailMatch[1]!, bankStatementDetailMatch[2]!);
  }

  const reconciliationMatchReview = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/treasury\/reconciliation-matches\/([^/]+)$/);
  if (request.method === "PATCH" && reconciliationMatchReview) {
    return reviewReconciliationMatch(request, env, reconciliationMatchReview[1]!, reconciliationMatchReview[2]!, traceId);
  }

  const accountingProposalsMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/accounting-proposals$/);
  if (request.method === "GET" && accountingProposalsMatch) {
    return listAccountingProposals(request, env, accountingProposalsMatch[1]!);
  }
  if (request.method === "POST" && accountingProposalsMatch) {
    return createAccountingProposal(request, env, accountingProposalsMatch[1]!, traceId);
  }

  const proposalReviewMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/accounting-proposals\/([^/]+)\/review$/);
  if (request.method === "PATCH" && proposalReviewMatch) {
    return reviewAccountingProposal(request, env, proposalReviewMatch[1]!, proposalReviewMatch[2]!, traceId);
  }

  const proposalResubmitMatch = url.pathname.match(/^\/api\/v1\/orgs\/([^/]+)\/accounting-proposals\/([^/]+)\/resubmit$/);
  if (request.method === "POST" && proposalResubmitMatch) {
    return resubmitAccountingProposal(request, env, proposalResubmitMatch[1]!, proposalResubmitMatch[2]!, traceId);
  }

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
  },

  async scheduled(
    _controller: ScheduledInvocation,
    env: Env,
    context: ScheduledExecutionContext
  ): Promise<void> {
    context.waitUntil(Promise.allSettled([dispatchScheduledNotifications(env), processPendingSyncfyWebhooks(env, 10)]));
  }
};
