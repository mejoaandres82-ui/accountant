import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { decimalToMinorUnits } from "./bank-statement-csv";
import { HttpError } from "./errors";
import type { Env } from "./types";

type RequestContext = { user_id: string; scopes?: unknown };
type SyncfyAuth = { kind: "api_key" | "token"; value: string };
type SyncfyEnvelope<T> = { status?: boolean; code?: number; message?: string | null; response?: T };
type SyncfyCredential = Record<string, unknown> & {
  id_credential?: string;
  id_user?: string;
  id_site?: string;
  is_authorized?: boolean | number | string;
  is_twofa?: boolean | number | string;
  dt_refresh?: number | string | null;
  site?: { name?: string };
  site_organization?: { name?: string };
};
type SyncfyAccount = Record<string, unknown> & {
  id_account?: string;
  id_credential?: string;
  id_user?: string;
  name?: string;
  number?: string | number | null;
  currency?: string;
  currency_code?: string;
  balance?: string | number | null;
  site?: { name?: string };
};
type SyncfyTransaction = Record<string, unknown> & {
  id_transaction?: string;
  id_account?: string;
  id_credential?: string;
  description?: string;
  amount?: string | number;
  currency?: string;
  reference?: string | null;
  dt_transaction?: number | string;
  is_deleted?: boolean | number;
};
type SyncfyWebhookClaim = {
  id: string;
  organization_id: string;
  legal_entity_id: string;
  provider_user_ref: string;
  provider_credential_ref: string | null;
  provider_event_id: string;
  event_type: string;
  attempt_count: number;
};

const SYNCFY_API_BASE = "https://opendata-api.syncfy.com/v1";
const SYNCFY_WIDGET_JS = "https://www.syncfy.com/widget/v3/syncfy-authentication-widget.js";
const SYNCFY_WIDGET_CSS = "https://www.syncfy.com/widget/v3/syncfy-authentication-widget.css";
const SYNCFY_WEBHOOK_EVENTS = ["credential_create", "credential_update", "refresh"] as const;
const MAX_SYNCFY_TRANSACTION_PAGES = 20;
const SYNCFY_TRANSACTION_PAGE_SIZE = 500;

function record(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_REQUEST", "A JSON object is required.");
  }
  return value as Record<string, unknown>;
}

function stringValue(value: unknown, field: string, max = 180): string {
  if (typeof value !== "string" && typeof value !== "number") {
    throw new HttpError(400, "INVALID_REQUEST", field + " is required.");
  }
  const result = String(value).trim();
  if (!result || result.length > max || /[\u0000-\u001f\u007f]/.test(result)) {
    throw new HttpError(400, "INVALID_REQUEST", field + " is invalid.");
  }
  return result;
}

async function requestBody(request: Request, maxBytes = 32_000): Promise<Record<string, unknown>> {
  const raw = await request.text();
  if (new TextEncoder().encode(raw).byteLength > maxBytes) {
    throw new HttpError(413, "REQUEST_TOO_LARGE", "The request exceeds the allowed size.");
  }
  try { return record(JSON.parse(raw)); }
  catch (error) {
    if (error instanceof HttpError) throw error;
    throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required.");
  }
}

function responseRows<T>(value: unknown): T[] {
  if (Array.isArray(value)) return value as T[];
  if (value && typeof value === "object") return [value as T];
  return [];
}

function apiKey(env: Env): string {
  const key = env.BANK_FEED_SYNCFY_API_KEY?.trim();
  if (!key) throw new HttpError(503, "SYNCFY_API_KEY_NOT_CONFIGURED", "Syncfy is not configured for this environment.");
  if (key.length < 16 || key.length > 512) {
    throw new HttpError(503, "SYNCFY_API_KEY_INVALID", "The Syncfy API key configuration is invalid.");
  }
  return key;
}

function webhookConfiguration(env: Env): { url: string; secretPath: string } {
  const configured = env.BANK_FEED_SYNCFY_WEBHOOK_URL?.trim();
  if (!configured) throw new HttpError(503, "SYNCFY_WEBHOOK_URL_NOT_CONFIGURED", "The protected Syncfy webhook URL is not configured.");
  let parsed: URL;
  try { parsed = new URL(configured); }
  catch { throw new HttpError(503, "SYNCFY_WEBHOOK_URL_INVALID", "The protected Syncfy webhook URL is invalid."); }
  const segments = parsed.pathname.split("/").filter(Boolean);
  const secretPath = segments[segments.length - 1] ?? "";
  if (parsed.protocol !== "https:" ||
      !parsed.pathname.includes("/api/v1/integrations/syncfy/webhook/") ||
      !/^[A-Za-z0-9_-]{32,180}$/.test(secretPath) ||
      parsed.search || parsed.hash) {
    throw new HttpError(503, "SYNCFY_WEBHOOK_URL_INVALID", "The Syncfy callback must be HTTPS and contain a high-entropy path secret.");
  }
  return { url: parsed.toString(), secretPath };
}

async function syncfyRequest<T>(
  env: Env,
  auth: SyncfyAuth,
  route: string,
  payload: Record<string, unknown>,
  method: "GET" | "POST" | "PUT" | "DELETE" = "POST"
): Promise<T> {
  const headers = new Headers({
    "Cache-Control": "no-cache",
    "Content-Type": "application/json",
    "X-Client-Identifier": "NODALTRA-AccountantOS",
    "X-Client-Version": "1.0.0",
    "Authorization": auth.kind === "api_key"
      ? "api_key api_key=" + auth.value
      : "TOKEN token=" + auth.value
  });
  const options: RequestInit = { method: "POST", headers };
  if (method !== "POST") headers.set("X-Http-Method-Override", method);
  if (method !== "DELETE") options.body = JSON.stringify(payload);

  let response: Response;
  try {
    response = await fetch(SYNCFY_API_BASE + route, options);
  } catch {
    throw new HttpError(502, "SYNCFY_NETWORK_ERROR", "Syncfy could not be reached.");
  }
  let envelope: SyncfyEnvelope<T>;
  try { envelope = await response.json() as SyncfyEnvelope<T>; }
  catch {
    throw new HttpError(502, "SYNCFY_INVALID_RESPONSE", "Syncfy returned an unreadable response.");
  }
  if (!response.ok || envelope.status !== true) {
    const providerCode = typeof envelope.code === "number" ? String(envelope.code) : "UNKNOWN";
    const error = new HttpError(502, "SYNCFY_PROVIDER_ERROR", "Syncfy rejected the request (provider code " + providerCode + ").");
    throw error;
  }
  return envelope.response as T;
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}

async function ensureSyncfyUser(
  env: Env,
  organizationId: string,
  legalEntityId: string,
  legalName: string,
  createdBy: string,
  authSubject: string
): Promise<string> {
  const existing = await getDb(env).begin(async (tx: any) => {
    await establishOrganizationContext(tx, organizationId, authSubject);
    return tx.unsafe(
      "SELECT provider_user_ref FROM treasury.bank_feed_provider_users " +
      "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND provider_code='syncfy' AND connection_status='active'",
      [organizationId, legalEntityId]
    );
  });
  if (existing.length) return String(existing[0].provider_user_ref);

  const externalReference = "nodaltra:" + organizationId + ":" + legalEntityId;
  const auth: SyncfyAuth = { kind: "api_key", value: apiKey(env) };
  let users = responseRows<Record<string, unknown>>(
    await syncfyRequest<unknown>(env, auth, "/users", { id_external: externalReference }, "GET")
  );
  let user = users.find(item => String(item.id_external ?? "") === externalReference);
  if (!user) {
    const created = await syncfyRequest<unknown>(env, auth, "/users", {
      id_external: externalReference,
      name: legalName.slice(0, 180)
    }, "POST");
    const createdValue = created && typeof created === "object" && "id_user" in created
      ? created as Record<string, unknown>
      : responseRows<Record<string, unknown>>(created)[0];
    if (!createdValue?.id_user) {
      users = responseRows<Record<string, unknown>>(
        await syncfyRequest<unknown>(env, auth, "/users", { id_external: externalReference }, "GET")
      );
      user = users.find(item => String(item.id_external ?? "") === externalReference);
    } else {
      user = createdValue;
    }
  }
  const rawProviderUserRef = user?.id_user;
  const providerUserRef = typeof rawProviderUserRef === "string" || typeof rawProviderUserRef === "number"
    ? String(rawProviderUserRef).trim()
    : "";
  if (!providerUserRef || providerUserRef.length > 180 || /[\\u0000-\\u001f\\u007f]/.test(providerUserRef)) {
    throw new HttpError(502, "SYNCFY_USER_CREATE_FAILED", "Syncfy did not return a valid provider user identifier.");
  }

  const saved = await getDb(env).begin(async (tx: any) => {
    const context = await establishOrganizationContext(tx, organizationId, authSubject);
    if (String(context.user_id) !== createdBy) {
      throw new HttpError(403, "SYNCFY_USER_CREATOR_MISMATCH", "The Syncfy user could not be linked to the active member.");
    }
    await tx.unsafe(
      "INSERT INTO treasury.bank_feed_provider_users " +
      "(organization_id,legal_entity_id,provider_code,provider_user_ref,external_reference,created_by) " +
      "VALUES ($1::uuid,$2::uuid,'syncfy',$3,$4,$5::uuid) " +
      "ON CONFLICT (provider_code,organization_id,legal_entity_id) DO NOTHING",
      [organizationId, legalEntityId, providerUserRef, externalReference, createdBy]
    );
    return tx.unsafe(
      "SELECT provider_user_ref FROM treasury.bank_feed_provider_users " +
      "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND provider_code='syncfy'",
      [organizationId, legalEntityId]
    );
  });
  if (!saved.length) throw new HttpError(503, "SYNCFY_USER_PERSIST_FAILED", "The Syncfy connection could not be initialized.");
  return String(saved[0].provider_user_ref);
}
async function ensureSyncfyWebhook(env: Env): Promise<void> {
  const key: SyncfyAuth = { kind: "api_key", value: apiKey(env) };
  const target = webhookConfiguration(env).url;
  const existing = responseRows<Record<string, unknown>>(
    await syncfyRequest<unknown>(env, key, "/webhooks", {}, "GET")
  );
  const match = existing.find(webhook =>
    String(webhook.url ?? "") === target &&
    Number(webhook.is_disabled ?? 0) === 0 &&
    Array.isArray(webhook.events) &&
    SYNCFY_WEBHOOK_EVENTS.every(event => (webhook.events as unknown[]).includes(event))
  );
  if (match) return;
  await syncfyRequest<unknown>(env, key, "/webhooks", {
    url: target,
    events: Array.from(SYNCFY_WEBHOOK_EVENTS)
  }, "POST");
}

async function createSyncfySessionToken(env: Env, providerUserRef: string): Promise<string> {
  const result = await syncfyRequest<unknown>(env, {
    kind: "api_key",
    value: apiKey(env)
  }, "/sessions", { id_user: providerUserRef }, "POST");
  const token = result && typeof result === "object"
    ? (result as Record<string, unknown>).token
    : undefined;
  if (typeof token !== "string" || !token.trim()) {
    throw new HttpError(502, "SYNCFY_SESSION_FAILED", "Syncfy did not return a session token.");
  }
  return token;
}

async function establishOrganizationContext(
  tx: any, organizationId: string, subject: string
): Promise<RequestContext> {
  const rows = await tx.unsafe(
    "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
    [organizationId, subject]
  );
  const ctx = rows[0] as RequestContext | undefined;
  if (!ctx) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active organization membership is required.");
  return ctx;
}

async function permissionSet(tx: any): Promise<Record<string, boolean>> {
  const rows = await tx.unsafe(
    "SELECT platform.has_permission('legal_entity.read') AS can_read_all," +
    "platform.has_permission('legal_entity.read_own') AS can_read_own," +
    "platform.has_permission('treasury.account.manage') AS can_manage_accounts"
  );
  return (rows[0] ?? {}) as Record<string, boolean>;
}

function assertEntityAccess(context: RequestContext, permissions: Record<string, boolean>, legalEntityId: string): void {
  if (permissions.can_read_all === true) return;
  const scopes = context.scopes && typeof context.scopes === "object"
    ? context.scopes as Record<string, unknown>
    : {};
  const allowed = Array.isArray(scopes.legalEntityIds) && scopes.legalEntityIds.some(
    value => typeof value === "string" && value.toLowerCase() === legalEntityId.toLowerCase()
  );
  if (permissions.can_read_own !== true || !allowed) {
    throw new HttpError(403, "LEGAL_ENTITY_SCOPE_REQUIRED", "The legal entity is outside your assigned scope.");
  }
}

export async function createSyncfySession(
  request: Request, env: Env, orgId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const body = await requestBody(request);
  const legalEntityId = assertUuid(String(body.legalEntityId ?? ""));

  const context = await getDb(env).begin(async (tx: any) => {
    const requestContext = await establishOrganizationContext(tx, organizationId, auth.subject);
    const perms = await permissionSet(tx);
    if (perms.can_manage_accounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.manage permission is required.");
    }
    assertEntityAccess(requestContext, perms, legalEntityId);
    const rows = await tx.unsafe(
      "SELECT id,legal_name FROM tenancy.legal_entities " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid AND status='active'",
      [organizationId, legalEntityId]
    );
    if (!rows.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The active legal entity was not found.");
    return { userId: String(requestContext.user_id), legalName: String(rows[0].legal_name) };
  });

  const mode = env.BANK_FEED_SYNCFY_MODE?.trim().toLowerCase();
  if (mode !== "sandbox" && mode !== "production") {
    throw new HttpError(503, "SYNCFY_MODE_NOT_CONFIGURED", "Configura explícitamente Syncfy en modo sandbox o producción.");
  }
  const providerUserRef = await ensureSyncfyUser(
    env, organizationId, legalEntityId, context.legalName, context.userId, auth.subject
  );
  await ensureSyncfyWebhook(env);
  const sessionToken = await createSyncfySessionToken(env, providerUserRef);
  return Response.json({
    provider: "syncfy",
    legalEntityId,
    providerUserRef,
    sessionToken,
    mode,
    widget: {
      scriptUrl: SYNCFY_WIDGET_JS,
      styleUrl: SYNCFY_WIDGET_CSS,
      country: "MX",
      locale: "es"
    },
    message: "El titular autoriza el acceso dentro del widget de Syncfy. NODALTRA no recibe ni almacena credenciales bancarias."
  }, { headers: { "Cache-Control": "no-store" } });
}

function safeMaskedReference(value: unknown): string | null {
  if (value === undefined || value === null) return null;
  const source = String(value).trim();
  if (!source) return null;
  const normalized = source.replace(/[^A-Za-z0-9]/g, "");
  if (normalized.length < 4) return null;
  return "•••• " + normalized.slice(-4);
}

function currencyCode(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const code = value.trim().toUpperCase();
  return /^[A-Z]{3}$/.test(code) ? code : null;
}

function safeNumeric(value: unknown): string | null {
  if (typeof value !== "number" && typeof value !== "string") return null;
  const candidate = String(value).trim();
  if (!candidate || !/^-?(0|[1-9]\d*)(\.\d{1,6})?$/.test(candidate)) return null;
  return candidate;
}

function syncfyCredentialAuthorized(credential: SyncfyCredential): boolean {
  if (credential.is_authorized === false || credential.is_authorized === 0 || credential.is_authorized === "0") return false;
  const status = typeof credential.status === "string" ? credential.status.toLowerCase() : "";
  return !["error", "disabled", "unauthorized", "reauthentication_required"].includes(status);
}

function syncfyEpochToIso(value: unknown): string | null {
  if (typeof value !== "number" && typeof value !== "string") return null;
  const numeric = Number(value);
  if (!Number.isFinite(numeric) || numeric <= 0) return null;
  const milliseconds = numeric > 10_000_000_000 ? numeric : numeric * 1000;
  try { return new Date(milliseconds).toISOString(); }
  catch { return null; }
}

async function getSyncfyUserForRequest(
  request: Request, env: Env, organizationId: string, legalEntityId: string, manage = true
): Promise<{ context: RequestContext; providerUserRef: string; subject: string }> {
  const auth = await authenticate(request, env);
  const result = await getDb(env).begin(async (tx: any) => {
    const context = await establishOrganizationContext(tx, organizationId, auth.subject);
    const perms = await permissionSet(tx);
    if (manage && perms.can_manage_accounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.manage permission is required.");
    }
    if (!manage && perms.can_read_all !== true && perms.can_read_own !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Legal entity read permission is required.");
    }
    assertEntityAccess(context, perms, legalEntityId);
    const rows = await tx.unsafe(
      "SELECT provider_user_ref FROM treasury.bank_feed_provider_users " +
      "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND provider_code='syncfy' AND connection_status='active'",
      [organizationId, legalEntityId]
    );
    if (!rows.length) throw new HttpError(404, "SYNCFY_USER_NOT_FOUND", "Primero inicia la conexión bancaria de esta entidad.");
    return { context, providerUserRef: String(rows[0].provider_user_ref) };
  });
  return { ...result, subject: auth.subject };
}

async function loadCredentialAndAccounts(
  env: Env, providerUserRef: string, credentialId: string
): Promise<{ credential: SyncfyCredential; accounts: SyncfyAccount[] }> {
  const token = await createSyncfySessionToken(env, providerUserRef);
  const credentialRows = responseRows<SyncfyCredential>(
    await syncfyRequest<unknown>(env, { kind: "token", value: token }, "/credentials", {
      id_credential: credentialId
    }, "GET")
  );
  const credential = credentialRows.find(row => String(row.id_credential ?? "") === credentialId) ?? credentialRows[0];
  if (!credential || String(credential.id_credential ?? "") !== credentialId ||
      String(credential.id_user ?? "") !== providerUserRef) {
    throw new HttpError(404, "SYNCFY_CREDENTIAL_NOT_FOUND", "Syncfy no encontró la conexión autorizada para esta entidad.");
  }

  const accountRows = responseRows<SyncfyAccount>(
    await syncfyRequest<unknown>(env, { kind: "token", value: token }, "/accounts", {
      id_credential: credentialId,
      limit: 200,
      skip: 0
    }, "GET")
  );
  const accounts = accountRows.filter(account =>
    typeof account.id_account === "string" &&
    String(account.id_credential ?? credentialId) === credentialId &&
    String(account.id_user ?? providerUserRef) === providerUserRef
  );
  return { credential, accounts };
}

function normalizedSyncfyAccount(account: SyncfyAccount, credential: SyncfyCredential): Record<string, unknown> {
  const site = account.site && typeof account.site === "object" ? account.site : {};
  const credentialSite = credential.site && typeof credential.site === "object" ? credential.site : {};
  const organizationSite = credential.site_organization && typeof credential.site_organization === "object"
    ? credential.site_organization
    : {};
  const bankName = String(site.name ?? credentialSite.name ?? organizationSite.name ?? "Institución bancaria").slice(0, 180);
  const accountName = String(account.name ?? "Cuenta bancaria").slice(0, 180);
  const number = account.number;
  const mask = safeMaskedReference(number);
  const code = currencyCode(account.currency) ?? currencyCode(account.currency_code);
  return {
    providerAccountId: String(account.id_account),
    bankName,
    accountName,
    accountReferenceMasked: mask,
    currencyCode: code,
    availableBalance: safeNumeric(account.balance)
  };
}

export async function discoverSyncfyCredential(
  request: Request, env: Env, orgId: string, credentialIdRaw: string
): Promise<Response> {
  const organizationId = assertUuid(orgId);
  const credentialId = stringValue(credentialIdRaw, "credentialId");
  const body = await requestBody(request);
  const legalEntityId = assertUuid(String(body.legalEntityId ?? ""));
  const user = await getSyncfyUserForRequest(request, env, organizationId, legalEntityId, true);
  const discovered = await loadCredentialAndAccounts(env, user.providerUserRef, credentialId);
  const credential = discovered.credential;
  const authorized = syncfyCredentialAuthorized(credential);
  const credentialStatus = authorized ? "authorized" : "reauthentication_required";
  const site = credential.site && typeof credential.site === "object" ? credential.site : {};
  const siteOrganization = credential.site_organization && typeof credential.site_organization === "object"
    ? credential.site_organization
    : {};
  const siteName = String(site.name ?? "").slice(0, 180) || null;
  const institutionName = String(siteOrganization.name ?? siteName ?? "").slice(0, 180) || null;

  await getDb(env).unsafe(
    "SELECT treasury.upsert_syncfy_credential_snapshot($1,$2,$3,$4,$5,$6,$7::timestamptz)",
    [
      user.providerUserRef,
      credentialId,
      siteName,
      institutionName,
      credentialStatus,
      credential.is_twofa === true || credential.is_twofa === 1 || credential.is_twofa === "1",
      syncfyEpochToIso(credential.dt_refresh)
    ]
  );

  const normalized = discovered.accounts.map(account => normalizedSyncfyAccount(account, credential));
  await getDb(env).unsafe(
    "SELECT treasury.upsert_syncfy_provider_accounts($1,$2,$3::jsonb)",
    [user.providerUserRef, credentialId, JSON.stringify(normalized.map(account => ({
      provider_account_ref: account.providerAccountId,
      bank_name: account.bankName,
      account_name: account.accountName,
      account_reference_masked: account.accountReferenceMasked,
      currency_code: account.currencyCode,
      available_balance: account.availableBalance
    })))]
  );

  return Response.json({
    legalEntityId,
    credentialId,
    credentialStatus,
    requiresReauthentication: !authorized,
    accounts: normalized,
    message: authorized
      ? "Cuentas detectadas. Selecciona la cuenta local correspondiente para finalizar la vinculación."
      : "La institución solicita volver a autenticar la conexión. Usa la opción de reconectar antes de sincronizar."
  }, { headers: { "Cache-Control": "no-store" } });
}

export async function listSyncfyProviderAccounts(
  request: Request, env: Env, orgId: string
): Promise<Response> {
  const organizationId = assertUuid(orgId);
  const url = new URL(request.url);
  const legalEntityId = assertUuid(url.searchParams.get("legalEntityId") ?? "");
  const user = await getSyncfyUserForRequest(request, env, organizationId, legalEntityId, false);
  const rows = await getDb(env).begin(async (tx: any) => {
    await establishOrganizationContext(tx, organizationId, user.subject);
    return tx.unsafe(
      "SELECT a.provider_credential_id,c.provider_credential_ref,a.provider_account_ref,a.bank_name,a.account_name," +
      "a.account_reference_masked,a.currency_code,a.available_balance::text,a.mapping_status,a.mapped_bank_account_id," +
      "c.credential_status,c.site_name " +
      "FROM treasury.bank_feed_provider_accounts a " +
      "JOIN treasury.bank_feed_provider_credentials c ON c.organization_id=a.organization_id AND c.id=a.provider_credential_id " +
      "WHERE a.organization_id=$1::uuid AND a.legal_entity_id=$2::uuid AND a.provider_user_id=(" +
      "SELECT id FROM treasury.bank_feed_provider_users WHERE organization_id=$1::uuid AND provider_user_ref=$3) " +
      "ORDER BY c.created_at DESC,a.account_name",
      [organizationId, legalEntityId, user.providerUserRef]
    );
  });
  return Response.json({ organizationId, legalEntityId, accounts: rows }, {
    headers: { "Cache-Control": "no-store" }
  });
}

export async function mapSyncfyProviderAccount(
  request: Request, env: Env, orgId: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const body = await requestBody(request);
  const legalEntityId = assertUuid(String(body.legalEntityId ?? ""));
  const bankAccountId = assertUuid(String(body.bankAccountId ?? ""));
  const credentialId = stringValue(body.credentialId, "credentialId");
  const providerAccountId = stringValue(body.providerAccountId, "providerAccountId");
  const suppliedCurrency = body.currencyCode == null ? null : currencyCode(body.currencyCode);
  if (body.currencyCode != null && !suppliedCurrency) {
    throw new HttpError(400, "INVALID_CURRENCY", "La moneda debe ser un código ISO 4217 de tres letras.");
  }

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await establishOrganizationContext(tx, organizationId, auth.subject);
    const perms = await permissionSet(tx);
    if (perms.can_manage_accounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.manage permission is required.");
    }
    assertEntityAccess(context, perms, legalEntityId);
    const users = await tx.unsafe(
      "SELECT id,provider_user_ref FROM treasury.bank_feed_provider_users " +
      "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND provider_code='syncfy' AND connection_status='active'",
      [organizationId, legalEntityId]
    );
    const providerUser = users[0];
    if (!providerUser) throw new HttpError(404, "SYNCFY_USER_NOT_FOUND", "La entidad no tiene una conexión con Syncfy.");
    const accounts = await tx.unsafe(
      "SELECT a.id,a.provider_credential_ref,a.provider_account_ref,a.currency_code,a.account_reference_masked," +
      "c.id AS provider_credential_id,c.credential_status " +
      "FROM treasury.bank_feed_provider_accounts a " +
      "JOIN treasury.bank_feed_provider_credentials c ON c.organization_id=a.organization_id AND c.id=a.provider_credential_id " +
      "WHERE a.organization_id=$1::uuid AND a.legal_entity_id=$2::uuid AND a.provider_user_id=$3::uuid " +
      "AND c.provider_credential_ref=$4 AND a.provider_account_ref=$5 FOR UPDATE OF a",
      [organizationId, legalEntityId, providerUser.id, credentialId, providerAccountId]
    );
    const providerAccount = accounts[0];
    if (!providerAccount) throw new HttpError(404, "SYNCFY_ACCOUNT_NOT_FOUND", "La cuenta detectada no pertenece a esta conexión de Syncfy.");
    if (providerAccount.credential_status !== "authorized") {
      throw new HttpError(409, "SYNCFY_REAUTHENTICATION_REQUIRED", "La conexión bancaria requiere volver a autenticarse.");
    }

    const localRows = await tx.unsafe(
      "SELECT id,bank_name,account_reference_masked,currency_code,verification_status " +
      "FROM treasury.bank_accounts WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND id=$3::uuid FOR UPDATE",
      [organizationId, legalEntityId, bankAccountId]
    );
    const local = localRows[0];
    if (!local) throw new HttpError(404, "BANK_ACCOUNT_NOT_FOUND", "La cuenta local no existe en esta entidad.");
    if (local.verification_status !== "verified") {
      throw new HttpError(409, "BANK_ACCOUNT_NOT_VERIFIED", "Verifica primero la cuenta bancaria local.");
    }

    const providerCurrency = providerAccount.currency_code ? String(providerAccount.currency_code).trim() : suppliedCurrency;
    if (!providerCurrency) {
      throw new HttpError(409, "SYNCFY_CURRENCY_CONFIRMATION_REQUIRED", "Syncfy no devolvió la moneda de esta cuenta. Confirma la moneda usando el portal bancario antes de vincularla.");
    }
    if (String(local.currency_code).trim() !== providerCurrency) {
      throw new HttpError(409, "BANK_ACCOUNT_CURRENCY_MISMATCH", "La moneda de la cuenta local no coincide con la cuenta de Syncfy.");
    }
    if (providerAccount.account_reference_masked) {
      const providerSuffix = String(providerAccount.account_reference_masked).replace(/\D/g, "").slice(-4);
      const localSuffix = String(local.account_reference_masked).replace(/\D/g, "").slice(-4);
      if (providerSuffix && localSuffix && providerSuffix !== localSuffix) {
        throw new HttpError(409, "BANK_ACCOUNT_SUFFIX_MISMATCH", "Los últimos cuatro dígitos no coinciden. No se vinculó la cuenta.");
      }
    }

    const connectionRows = await tx.unsafe(
      "INSERT INTO treasury.bank_data_connections " +
      "(organization_id,legal_entity_id,bank_account_id,provider_code,provider_connection_ref,provider_account_ref," +
      "provider_user_ref,consent_reference,consent_scopes,consent_granted_at,connection_status,created_by) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,'syncfy',$4,$5,$6,'syncfy:'||$4,ARRAY['accounts','transactions']::text[],now(),'awaiting_first_sync',$7::uuid) " +
      "ON CONFLICT (provider_code,provider_connection_ref,provider_account_ref) DO UPDATE " +
      "SET legal_entity_id=EXCLUDED.legal_entity_id,bank_account_id=EXCLUDED.bank_account_id," +
      "provider_user_ref=EXCLUDED.provider_user_ref,consent_reference=EXCLUDED.consent_reference," +
      "consent_scopes=EXCLUDED.consent_scopes,consent_granted_at=EXCLUDED.consent_granted_at," +
      "consent_expires_at=NULL,connection_status='awaiting_first_sync',revoked_at=NULL,updated_at=now() " +
      "RETURNING id,connection_status",
      [organizationId, legalEntityId, bankAccountId, credentialId, providerAccountId, String(providerUser.provider_user_ref), String(context.user_id)]
    );

    await tx.unsafe(
      "UPDATE treasury.bank_feed_provider_accounts SET mapping_status='mapped',mapped_bank_account_id=$4::uuid," +
      "currency_code=$5,last_seen_at=now() WHERE organization_id=$1::uuid AND provider_credential_id=$2::uuid AND provider_account_ref=$3",
      [organizationId, String(providerAccount.provider_credential_id), providerAccountId, bankAccountId, providerCurrency]
    );
    const connection = connectionRows[0];
    const initialSyncEventId = "initial-map:" + String(connection.id);
    const initialSyncHash = await sha256("syncfy-initial-sync|" + String(connection.id) + "|" + credentialId + "|" + providerAccountId);
    await tx.unsafe(
      "SELECT treasury.enqueue_syncfy_webhook($1,$2,$3,'refresh',false,$4)",
      [String(providerUser.provider_user_ref), credentialId, initialSyncEventId, initialSyncHash]
    );
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'treasury.syncfy_account.mapped','bank_feed_connection',$3::uuid,$4::uuid,$5::jsonb)",
      [organizationId, String(context.user_id), String(connection.id), traceId,
        JSON.stringify({ providerCode: "syncfy", credentialId, providerAccountId, bankAccountId, legalEntityId })]
    );
    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) " +
      "VALUES ($1::uuid,'bank_feed_connection',$2::uuid,'treasury.syncfy_account.mapped',$3::jsonb,now(),0)",
      [organizationId, String(connection.id), JSON.stringify({ connectionId: connection.id, providerCode: "syncfy", bankAccountId })]
    );
    return { connectionId: String(connection.id), status: String(connection.connection_status) };
  });

  return Response.json({
    organizationId,
    connection: result,
    message: "Cuenta vinculada. Syncfy entregará las actualizaciones automáticas; las coincidencias contables seguirán sujetas a revisión."
  }, { status: 201, headers: { "Cache-Control": "no-store" } });
}

export async function revokeSyncfyCredential(
  request: Request, env: Env, orgId: string, credentialIdRaw: string, traceId: string
): Promise<Response> {
  const organizationId = assertUuid(orgId);
  const body = await requestBody(request);
  const legalEntityId = assertUuid(String(body.legalEntityId ?? ""));
  const credentialId = stringValue(credentialIdRaw,"credentialId");
  const user = await getSyncfyUserForRequest(request,env,organizationId,legalEntityId,true);

  // Confirm the credential belongs to this provider user before asking Syncfy to revoke it.
  const discovered = await loadCredentialAndAccounts(env,user.providerUserRef,credentialId);
  if (String(discovered.credential.id_user ?? user.providerUserRef)!==user.providerUserRef) {
    throw new HttpError(403,"SYNCFY_CREDENTIAL_TENANT_MISMATCH","The credential does not belong to this legal entity.");
  }

  const sessionToken = await createSyncfySessionToken(env,user.providerUserRef);
  const providerResult = await syncfyRequest<unknown>(
    env,{kind:"token",value:sessionToken},
    "/credentials/"+encodeURIComponent(credentialId),{},"DELETE"
  );
  if (providerResult !== true) {
    throw new HttpError(502,"SYNCFY_REVOCATION_FAILED","Syncfy did not confirm credential revocation.");
  }

  const result = await getDb(env).begin(async (tx:any) => {
    const context = await establishOrganizationContext(tx,organizationId,user.subject);
    const perms = await permissionSet(tx);
    if (perms.can_manage_accounts !== true) {
      throw new HttpError(403,"PERMISSION_DENIED","The treasury.account.manage permission is required.");
    }
    assertEntityAccess(context,perms,legalEntityId);
    const credentialRows = await tx.unsafe(
      "SELECT id FROM treasury.bank_feed_provider_credentials " +
      "WHERE organization_id=$1::uuid AND provider_credential_ref=$2 AND provider_user_id=(" +
      "SELECT id FROM treasury.bank_feed_provider_users WHERE organization_id=$1::uuid AND legal_entity_id=$3::uuid " +
      "AND provider_code='syncfy' AND provider_user_ref=$4) FOR UPDATE",
      [organizationId,credentialId,legalEntityId,user.providerUserRef]
    );
    if (!credentialRows.length) {
      throw new HttpError(404,"SYNCFY_CREDENTIAL_NOT_FOUND","The Syncfy credential is not linked to this legal entity.");
    }
    const localCredentialId=String(credentialRows[0].id);
    const revoked = await tx.unsafe(
      "SELECT treasury.revoke_syncfy_credential($1,$2) AS result",
      [user.providerUserRef,credentialId]
    );
    const details = revoked[0]?.result ?? {};
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'treasury.syncfy_credential.revoked','bank_feed_provider_credential',$3::uuid,$4::uuid,$5::jsonb)",
      [organizationId,String(context.user_id),localCredentialId,traceId,
        JSON.stringify({providerCode:"syncfy",legalEntityId,credentialId,details})]
    );
    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) " +
      "VALUES ($1::uuid,'bank_feed_provider_credential',$2::uuid,'treasury.syncfy_credential.revoked',$3::jsonb,now(),0)",
      [organizationId,localCredentialId,JSON.stringify({providerCode:"syncfy",legalEntityId,credentialId})]
    );
    return details;
  });
  return Response.json({
    organizationId,
    credentialId,
    revoked:true,
    details:result,
    message:"La credencial fue revocada en Syncfy y los eventos pendientes quedaron bloqueados. La cuenta local y su historial contable se conservaron."
  },{headers:{"Cache-Control":"no-store"}});
}

function constantTimeEqual(left: string, right: string): boolean {
  const a = new TextEncoder().encode(left);
  const b = new TextEncoder().encode(right);
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i]! ^ b[i]!;
  return diff === 0;
}

function webhookEventType(body: Record<string, unknown>): string {
  const raw = body.event ?? body.event_type ?? body.type;
  return typeof raw === "string" ? raw.trim().toLowerCase() : "";
}

function isExecuting(value: unknown): boolean {
  return value === true || value === 1 || value === "1" || value === "true";
}

export interface ParsedSyncfyWebhookNotification {
  providerUserRef: string;
  eventType: "credential_create" | "credential_update" | "refresh";
  credentialRef: string | null;
  credentialEndpoints: string[];
  accountEndpoints: string[];
  transactionEndpoints: string[];
  executing: boolean;
  eventReference: string | null;
}

export function parseSyncfyWebhookNotification(value: unknown): ParsedSyncfyWebhookNotification {
  const body = record(value);
  const providerUserRef = stringValue(body.id_user, "id_user");
  const eventType = webhookEventType(body);
  if (!(SYNCFY_WEBHOOK_EVENTS as readonly string[]).includes(eventType)) {
    throw new HttpError(400, "SYNCFY_WEBHOOK_EVENT_UNSUPPORTED", "The Syncfy notification event is not supported.");
  }
  const endpoints = record(body.endpoints);
  const credentialEndpoints = syncfyEndpointList(endpoints.credential, "credentials");
  if (!credentialEndpoints.length) {
    throw new HttpError(400, "SYNCFY_CREDENTIAL_ENDPOINT_REQUIRED", "The Syncfy notification is missing its credential endpoint.");
  }
  const accountEndpoints = endpoints.accounts == null
    ? []
    : syncfyEndpointList(endpoints.accounts, "accounts");
  const transactionEndpoints = endpoints.transactions == null
    ? []
    : syncfyEndpointList(endpoints.transactions, "transactions");
  if (eventType === "refresh" && (!accountEndpoints.length || !transactionEndpoints.length)) {
    throw new HttpError(400, "SYNCFY_REFRESH_ENDPOINTS_REQUIRED", "The Syncfy refresh notification is missing account or transaction endpoints.");
  }
  const credentialRef = body.id_credential == null || body.id_credential === ""
    ? null
    : stringValue(body.id_credential, "id_credential");
  const jobId = body.id_job_uuid ?? body.id_job ?? body.rid;
  const eventReference = typeof jobId === "string" && jobId.trim() ? jobId.trim() : null;
  return {
    providerUserRef,
    eventType: eventType as ParsedSyncfyWebhookNotification["eventType"],
    credentialRef,
    credentialEndpoints,
    accountEndpoints,
    transactionEndpoints,
    executing: isExecuting(body.is_executing),
    eventReference
  };
}

function syncfyEndpointList(value: unknown, resource: "credentials" | "accounts" | "transactions"): string[] {
  if (!Array.isArray(value) || value.length > 100) {
    throw new HttpError(400, "SYNCFY_WEBHOOK_ENDPOINTS_INVALID", "The Syncfy notification endpoint list is invalid.");
  }
  const result: string[] = [];
  for (const raw of value) {
    if (typeof raw !== "string" || raw.length > 500) {
      throw new HttpError(400, "SYNCFY_WEBHOOK_ENDPOINTS_INVALID", "A Syncfy endpoint reference is invalid.");
    }
    let parsed: URL;
    try {
      parsed = new URL(raw, "https://sync.paybook.com");
    } catch {
      throw new HttpError(400, "SYNCFY_WEBHOOK_ENDPOINTS_INVALID", "A Syncfy endpoint reference is invalid.");
    }
    const allowedHosts = new Set(["sync.paybook.com", "opendata-api.syncfy.com"]);
    const path = parsed.pathname;
    if (parsed.protocol !== "https:" || !allowedHosts.has(parsed.hostname) ||
        parsed.username || parsed.password || parsed.hash ||
        path.includes("..") || path.includes("//") ||
        !(path.toLowerCase().includes("/" + resource + "/") || path.toLowerCase().endsWith("/" + resource))) {
      throw new HttpError(400, "SYNCFY_WEBHOOK_ENDPOINTS_INVALID", "The Syncfy notification contains an untrusted endpoint reference.");
    }
    result.push(path + parsed.search);
  }
  return result;
}

export async function receiveSyncfyWebhook(
  request: Request, env: Env, suppliedSecret: string
): Promise<Response> {
  const configured = webhookConfiguration(env);
  if (!constantTimeEqual(configured.secretPath, suppliedSecret)) {
    throw new HttpError(404, "SYNCFY_WEBHOOK_NOT_FOUND", "The webhook endpoint does not exist.");
  }
  const raw = await request.text();
  if (new TextEncoder().encode(raw).byteLength > 64_000) {
    throw new HttpError(413, "SYNCFY_WEBHOOK_TOO_LARGE", "The Syncfy notification exceeds the allowed size.");
  }
  let body: Record<string, unknown>;
  try { body = record(JSON.parse(raw)); }
  catch { throw new HttpError(400, "SYNCFY_WEBHOOK_INVALID_JSON", "The Syncfy notification is not valid JSON."); }

  const notification = parseSyncfyWebhookNotification(body);
  if (notification.executing) {
    return Response.json({ handshake: "NODALTRA-ACK", accepted: true, queued: false, reason: "provider_sync_still_running" }, {
      status: 200,
      headers: { "Cache-Control": "no-store" }
    });
  }

  const payloadHash = await sha256(raw);
  const providerEventId = notification.eventType + ":" +
    (notification.eventReference ?? (await sha256(notification.providerUserRef + "|" + payloadHash)).slice(0, 48));

  const result = await getDb(env).unsafe(
    "SELECT treasury.enqueue_syncfy_webhook($1,$2,$3,$4,false,$5) AS result",
    [notification.providerUserRef, notification.credentialRef, providerEventId.slice(0, 180), notification.eventType, payloadHash]
  );
  return Response.json({
    handshake: "NODALTRA-ACK",
    ...(result[0]?.result ?? { accepted: true }),
    provider: "syncfy"
  }, {
    status: 200,
    headers: { "Cache-Control": "no-store" }
  });
}

function syncfyDate(value: unknown): string {
  const numeric = typeof value === "number" || typeof value === "string" ? Number(value) : Number.NaN;
  if (!Number.isFinite(numeric) || numeric <= 0) throw new HttpError(502, "SYNCFY_TRANSACTION_DATE_INVALID", "Syncfy returned a transaction without a valid date.");
  const milliseconds = numeric > 10_000_000_000 ? numeric : numeric * 1000;
  return new Date(milliseconds).toISOString().slice(0, 10);
}

function providerBoolean(value: unknown): boolean {
  return value === true || value === 1 || value === "1" || value === "true";
}

async function normalizeSyncfyTransactions(
  rows: SyncfyTransaction[],
  currency: string,
  providerUserRef: string,
  credentialRef: string,
  accountRef: string
): Promise<Array<Record<string, unknown>>> {
  const normalized: Array<Record<string, unknown>> = [];
  for (const tx of rows) {
    if (providerBoolean(tx.is_deleted)) continue;
    const id = typeof tx.id_transaction === "string" ? tx.id_transaction.trim() : "";
    if (!id) throw new HttpError(502, "SYNCFY_TRANSACTION_ID_INVALID", "Syncfy returned a transaction without an identifier.");
    const txCurrency = currencyCode(tx.currency) ?? currency;
    if (txCurrency !== currency) {
      throw new HttpError(409, "SYNCFY_TRANSACTION_CURRENCY_MISMATCH", "Syncfy returned a movement in a different currency from the linked bank account.");
    }
    const rawAmount = typeof tx.amount === "number" || typeof tx.amount === "string" ? String(tx.amount) : "";
    let amount: string;
    try {
      const minor = decimalToMinorUnits(rawAmount, currency);
      amount = minor.decimal;
    } catch {
      throw new HttpError(502, "SYNCFY_TRANSACTION_AMOUNT_INVALID", "Syncfy returned a transaction with invalid monetary precision.");
    }
    const bookingDate = syncfyDate(tx.dt_transaction);
    const description = typeof tx.description === "string" && tx.description.trim()
      ? tx.description.trim().slice(0, 500)
      : "Movimiento bancario";
    const reference = typeof tx.reference === "string" ? tx.reference.trim().slice(0, 180) : "";
    normalized.push({
      provider_transaction_id: id,
      booking_date: bookingDate,
      value_date: null,
      amount,
      description,
      reference,
      dedupe_key: await sha256("syncfy|" + providerUserRef + "|" + credentialRef + "|" + accountRef + "|" + id)
    });
  }
  return normalized;
}

async function syncfyTransactionsForAccount(
  env: Env,
  token: string,
  credentialRef: string,
  accountRef: string,
  currency: string,
  lastSuccessfulSyncAt: unknown
): Promise<SyncfyTransaction[]> {
  const since = lastSuccessfulSyncAt
    ? Math.max(0, Math.floor(new Date(String(lastSuccessfulSyncAt)).getTime() / 1000) - 172800)
    : null;
  const all: SyncfyTransaction[] = [];
  for (let page = 0; page < MAX_SYNCFY_TRANSACTION_PAGES; page++) {
    const payload: Record<string, unknown> = {
      id_credential: credentialRef,
      id_account: accountRef,
      limit: SYNCFY_TRANSACTION_PAGE_SIZE,
      skip: page * SYNCFY_TRANSACTION_PAGE_SIZE
    };
    if (since !== null && Number.isFinite(since)) payload.dt_refresh_from = since;
    const rows = responseRows<SyncfyTransaction>(
      await syncfyRequest<unknown>(env, { kind: "token", value: token }, "/transactions", payload, "GET")
    );
    all.push(...rows);
    if (rows.length < SYNCFY_TRANSACTION_PAGE_SIZE) return all;
  }
  throw new HttpError(503, "SYNCFY_BACKFILL_PAGE_LIMIT", "The Syncfy transaction backlog exceeds the automatic processing limit. It will be retried without advancing the sync checkpoint.");
}

async function processOneSyncfyWebhook(env: Env, event: SyncfyWebhookClaim): Promise<void> {
  const token = await createSyncfySessionToken(env, event.provider_user_ref);
  const allCredentialRows = responseRows<SyncfyCredential>(
    await syncfyRequest<unknown>(env, { kind: "token", value: token }, "/credentials", {}, "GET")
  );
  const credentials = allCredentialRows.filter(credential =>
    typeof credential.id_credential === "string" &&
    String(credential.id_user ?? event.provider_user_ref) === event.provider_user_ref &&
    (!event.provider_credential_ref || credential.id_credential === event.provider_credential_ref)
  );
  if (!credentials.length) {
    if (event.provider_credential_ref) {
      throw new HttpError(502, "SYNCFY_CREDENTIAL_NOT_FOUND", "Syncfy no longer exposes the credential linked to this notification.");
    }
    return;
  }

  for (const credential of credentials) {
    const credentialRef = String(credential.id_credential);
    const authorized = syncfyCredentialAuthorized(credential);
    const site = credential.site && typeof credential.site === "object" ? credential.site : {};
    const siteOrganization = credential.site_organization && typeof credential.site_organization === "object"
      ? credential.site_organization
      : {};
    await getDb(env).unsafe(
      "SELECT treasury.upsert_syncfy_credential_snapshot($1,$2,$3,$4,$5,$6,$7::timestamptz)",
      [
        event.provider_user_ref,
        credentialRef,
        String(site.name ?? "").slice(0, 180) || null,
        String(siteOrganization.name ?? site.name ?? "").slice(0, 180) || null,
        authorized ? "authorized" : "reauthentication_required",
        credential.is_twofa === true || credential.is_twofa === 1,
        syncfyEpochToIso(credential.dt_refresh)
      ]
    );
    if (!authorized) continue;

    const accountRows = responseRows<SyncfyAccount>(
      await syncfyRequest<unknown>(env, { kind: "token", value: token }, "/accounts", {
        id_credential: credentialRef,
        limit: 200,
        skip: 0
      }, "GET")
    );
    const accounts = accountRows.filter(account =>
      typeof account.id_account === "string" &&
      String(account.id_credential ?? credentialRef) === credentialRef &&
      String(account.id_user ?? event.provider_user_ref) === event.provider_user_ref
    );
    const normalizedAccounts = accounts.map(account => normalizedSyncfyAccount(account, credential));
    await getDb(env).unsafe(
      "SELECT treasury.upsert_syncfy_provider_accounts($1,$2,$3::jsonb)",
      [event.provider_user_ref, credentialRef, JSON.stringify(normalizedAccounts.map(account => ({
        provider_account_ref: account.providerAccountId,
        bank_name: account.bankName,
        account_name: account.accountName,
        account_reference_masked: account.accountReferenceMasked,
        currency_code: account.currencyCode,
        available_balance: account.availableBalance
      })))]
    );

    const mapped = await getDb(env).unsafe(
      "SELECT * FROM treasury.list_syncfy_mapped_accounts($1,$2)",
      [event.provider_user_ref, credentialRef]
    );
    for (const linked of mapped as unknown as Array<Record<string, unknown>>) {
      const accountRef = String(linked.provider_account_ref);
      const currency = String(linked.currency_code).trim().toUpperCase();
      const transactions = await syncfyTransactionsForAccount(
        env, token, credentialRef, accountRef, currency, linked.last_successful_sync_at
      );
      const normalized = await normalizeSyncfyTransactions(
        transactions, currency, event.provider_user_ref, credentialRef, accountRef
      );
      for (let offset = 0, part = 0; offset < normalized.length; offset += 500, part++) {
        const chunk = normalized.slice(offset, offset + 500);
        const dates = chunk.map(row => String(row.booking_date)).sort();
        const periodStart = dates[0];
        const periodEnd = dates[dates.length - 1];
        if (!periodStart || !periodEnd) continue;
        const eventId = "syncfy-" + (await sha256(event.provider_event_id + "|" + accountRef + "|" + part)).slice(0, 48);
        const payloadHash = await sha256(JSON.stringify(chunk));
        await getDb(env).unsafe(
          "SELECT treasury.ingest_syncfy_bank_feed_event($1,$2,$3,$4,$5,$6::date,$7::date,$8,$9::jsonb)",
          [
            event.provider_user_ref,
            credentialRef,
            accountRef,
            eventId,
            payloadHash,
            periodStart,
            periodEnd,
            currency,
            JSON.stringify(chunk)
          ]
        );
      }
      await getDb(env).unsafe(
        "SELECT treasury.mark_syncfy_account_synced($1,$2,$3)",
        [event.provider_user_ref, credentialRef, accountRef]
      );
    }
  }
}
export async function processPendingSyncfyWebhooks(env: Env, limit = 10): Promise<void> {
  if (!env.BANK_FEED_SYNCFY_API_KEY?.trim()) return;
  await getDb(env).unsafe(
    "SELECT treasury.enqueue_due_syncfy_webhook_events($1::integer)",
    [limit]
  );
  const claimed = await getDb(env).unsafe(
    "SELECT * FROM treasury.claim_syncfy_webhook_events($1::integer)",
    [limit]
  );
  let processed = 0;
  let failed = 0;
  for (const raw of claimed as unknown as SyncfyWebhookClaim[]) {
    try {
      await processOneSyncfyWebhook(env, raw);
      await getDb(env).unsafe(
        "SELECT treasury.finish_syncfy_webhook_event($1::uuid,true,NULL)",
        [raw.id]
      );
      processed++;
    } catch (error) {
      const code = error instanceof HttpError ? error.code : "SYNCFY_PROCESSING_ERROR";
      await getDb(env).unsafe(
        "SELECT treasury.finish_syncfy_webhook_event($1::uuid,false,$2)",
        [raw.id, code]
      );
      failed++;
    }
  }
  if (claimed.length) {
    console.log("syncfy_webhook_dispatch", JSON.stringify({ claimed: claimed.length, processed, failed }));
  }
}
