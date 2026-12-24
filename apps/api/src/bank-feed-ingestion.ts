import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { decimalToMinorUnits } from "./bank-statement-csv";
import { HttpError } from "./errors";
import type { Env } from "./types";

type RequestContext = { user_id: string; scopes?: unknown };
type PermissionSet = { canReadAll?: boolean; canReadOwn?: boolean; canManageAccounts?: boolean };

export interface NormalizedBankFeedTransaction {
  providerTransactionId: string;
  bookingDate: string;
  valueDate: string | null;
  amount: string;
  description: string;
  reference: string;
  dedupeKey?: string;
}

export interface NormalizedBankFeedEvent {
  eventId: string;
  eventType: "transactions.updated";
  connectionRef: string;
  accountRef: string;
  periodStart: string;
  periodEnd: string;
  currencyCode: string;
  openingBalance: string | null;
  closingBalance: string | null;
  transactions: NormalizedBankFeedTransaction[];
}

function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", "A JSON object is required.");
  }
  return value as Record<string, unknown>;
}

function boundedString(value: unknown, field: string, max = 180): string {
  if (typeof value !== "string") throw new HttpError(400, "INVALID_BANK_FEED_EVENT", `${field} is required.`);
  const result = value.trim();
  if (!result || result.length > max || /[\u0000-\u001f\u007f]/.test(result)) {
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", `${field} is invalid.`);
  }
  return result;
}

function isoDate(value: unknown, field: string): string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", `${field} must use YYYY-MM-DD.`);
  }
  const date = new Date(value + "T00:00:00.000Z");
  if (!Number.isFinite(date.getTime()) || date.toISOString().slice(0, 10) !== value) {
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", `${field} is not a calendar date.`);
  }
  return value;
}

function optionalAmount(value: unknown, field: string, currency: string): string | null {
  if (value === undefined || value === null || value === "") return null;
  if (typeof value !== "string") throw new HttpError(400, "INVALID_BANK_FEED_EVENT", `${field} must be a decimal string.`);
  try {
    decimalToMinorUnits(value, currency);
    return value;
  } catch {
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", `${field} has invalid precision or format.`);
  }
}

export function parseNormalizedBankFeedEvent(value: unknown): NormalizedBankFeedEvent {
  const body = object(value);
  const eventType = body.eventType;
  if (eventType !== "transactions.updated") {
    throw new HttpError(400, "UNSUPPORTED_BANK_FEED_EVENT", "Only normalized transaction update events are accepted.");
  }
  const eventId = boundedString(body.eventId, "eventId");
  const connectionRef = boundedString(body.connectionRef, "connectionRef");
  const accountRef = boundedString(body.accountRef, "accountRef");
  const periodStart = isoDate(body.periodStart, "periodStart");
  const periodEnd = isoDate(body.periodEnd, "periodEnd");
  if (periodEnd < periodStart) throw new HttpError(400, "INVALID_BANK_FEED_EVENT", "The transaction period is reversed.");
  const currencyCode = typeof body.currencyCode === "string" ? body.currencyCode.trim().toUpperCase() : "";
  if (!/^[A-Z]{3}$/.test(currencyCode)) throw new HttpError(400, "INVALID_BANK_FEED_EVENT", "currencyCode must be an ISO 4217 code.");

  if (!Array.isArray(body.transactions) || body.transactions.length < 1 || body.transactions.length > 2000) {
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", "Provide between 1 and 2,000 transactions.");
  }
  const ids = new Set<string>();
  let movementMinor = 0n;
  const transactions = body.transactions.map((raw, index) => {
    const row = object(raw);
    const providerTransactionId = boundedString(row.providerTransactionId, `transactions[${index}].providerTransactionId`);
    if (ids.has(providerTransactionId)) throw new HttpError(400, "DUPLICATE_PROVIDER_TRANSACTION", "The event contains duplicate provider transaction identifiers.");
    ids.add(providerTransactionId);
    const bookingDate = isoDate(row.bookingDate, `transactions[${index}].bookingDate`);
    const valueDate = row.valueDate == null || row.valueDate === "" ? null : isoDate(row.valueDate, `transactions[${index}].valueDate`);
    if (bookingDate < periodStart || bookingDate > periodEnd) {
      throw new HttpError(400, "TRANSACTION_OUTSIDE_PERIOD", "Every transaction must fall within the declared event period.");
    }
    if (typeof row.amount !== "string") throw new HttpError(400, "INVALID_BANK_FEED_AMOUNT", "Amounts must be decimal strings to prevent floating-point rounding.");
    let minor: bigint;
    try {
      minor = BigInt(decimalToMinorUnits(row.amount, currencyCode).minor);
    } catch {
      throw new HttpError(400, "INVALID_BANK_FEED_AMOUNT", "A transaction amount has invalid precision or format.");
    }
    if (minor === 0n) throw new HttpError(400, "INVALID_BANK_FEED_AMOUNT", "Zero-value movements are not accepted.");
    movementMinor += minor;
    const description = boundedString(row.description, `transactions[${index}].description`, 500);
    const reference = row.reference == null || row.reference === "" ? "" : boundedString(row.reference, `transactions[${index}].reference`, 180);
    return { providerTransactionId, bookingDate, valueDate, amount: row.amount, description, reference };
  });

  const openingBalance = optionalAmount(body.openingBalance, "openingBalance", currencyCode);
  const closingBalance = optionalAmount(body.closingBalance, "closingBalance", currencyCode);
  if ((openingBalance === null) !== (closingBalance === null)) {
    throw new HttpError(400, "BANK_FEED_BALANCE_PAIR_REQUIRED", "Opening and closing balances must be supplied together.");
  }
  if (openingBalance !== null && closingBalance !== null) {
    const openMinor = BigInt(decimalToMinorUnits(openingBalance, currencyCode).minor);
    const closeMinor = BigInt(decimalToMinorUnits(closingBalance, currencyCode).minor);
    if (openMinor + movementMinor !== closeMinor) {
      throw new HttpError(400, "BANK_FEED_BALANCE_MISMATCH", "Opening balance plus signed movements must equal closing balance.");
    }
  }

  return {
    eventId, eventType, connectionRef, accountRef, periodStart, periodEnd, currencyCode,
    openingBalance, closingBalance, transactions
  };
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}

function hexBytes(value: string): ArrayBuffer {
  const buffer = new ArrayBuffer(value.length / 2);
  const bytes = new Uint8Array(buffer);
  for (let i = 0; i < bytes.length; i++) bytes[i] = Number.parseInt(value.slice(i * 2, i * 2 + 2), 16);
  return buffer;
}

export async function verifyBankFeedSignature(
  rawBody: string,
  header: string | null,
  secret: string,
  nowSeconds = Math.floor(Date.now() / 1000)
): Promise<boolean> {
  if (!header || !secret) return false;
  const fields = new Map(header.split(",").map(part => {
    const index = part.indexOf("=");
    return index < 1 ? ["", ""] : [part.slice(0, index).trim(), part.slice(index + 1).trim()];
  }));
  const timestamp = fields.get("t");
  const signature = fields.get("v1");
  if (!timestamp || !/^\d{10}$/.test(timestamp) || !signature || !/^[a-f0-9]{64}$/i.test(signature)) return false;
  const timestampSeconds = Number(timestamp);
  if (!Number.isSafeInteger(timestampSeconds) || Math.abs(nowSeconds - timestampSeconds) > 300) return false;
  try {
    const key = await crypto.subtle.importKey(
      "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]
    );
    return await crypto.subtle.verify(
      "HMAC", key, hexBytes(signature), new TextEncoder().encode(`${timestamp}.${rawBody}`)
    );
  } catch {
    return false;
  }
}

async function organizationContext(tx: any, orgId: string, subject: string): Promise<RequestContext> {
  const rows = await tx.unsafe(
    "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
    [orgId, subject]
  );
  const context = rows[0] as RequestContext | undefined;
  if (!context) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active organization membership is required.");
  return context;
}

async function permissions(tx: any): Promise<PermissionSet> {
  const rows = await tx.unsafe(
    "SELECT platform.has_permission('legal_entity.read') AS \"canReadAll\"," +
    "platform.has_permission('legal_entity.read_own') AS \"canReadOwn\"," +
    "platform.has_permission('treasury.account.manage') AS \"canManageAccounts\""
  );
  return (rows[0] ?? {}) as PermissionSet;
}

function assertEntityScope(context: RequestContext, perms: PermissionSet, legalEntityId: string): void {
  if (perms.canReadAll === true) return;
  const scopes = context.scopes && typeof context.scopes === "object" ? context.scopes as Record<string, unknown> : {};
  const allowed = Array.isArray(scopes.legalEntityIds) && scopes.legalEntityIds.some(
    value => typeof value === "string" && value.toLowerCase() === legalEntityId.toLowerCase()
  );
  if (perms.canReadOwn !== true || !allowed) {
    throw new HttpError(403, "LEGAL_ENTITY_SCOPE_REQUIRED", "The legal entity is outside your assigned scope.");
  }
}

async function requestObject(request: Request): Promise<Record<string, unknown>> {
  const raw = await request.text();
  if (new TextEncoder().encode(raw).byteLength > 32_000) {
    throw new HttpError(413, "BANK_FEED_CONNECTION_REQUEST_TOO_LARGE", "The connection request is too large.");
  }
  try { return object(JSON.parse(raw)); }
  catch (error) {
    if (error instanceof HttpError) throw error;
    throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required.");
  }
}

/**
 * Registers a provider-issued connection after the customer has completed the provider's
 * own consent flow. Only opaque connection/account references are accepted; no bank password,
 * provider API key, access token or refresh token is stored here.
 */
export async function registerBankFeedConnection(
  request: Request, env: Env, orgId: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const body = await requestObject(request);
  const legalEntityId = assertUuid(String(body.legalEntityId ?? ""));
  const bankAccountId = assertUuid(String(body.bankAccountId ?? ""));
  const providerCode = boundedString(body.providerCode, "providerCode", 40).toLowerCase();
  if (!/^[a-z0-9][a-z0-9_-]{1,39}$/.test(providerCode)) {
    throw new HttpError(400, "INVALID_BANK_FEED_PROVIDER", "providerCode is invalid.");
  }
  const allowedProviders = new Set((env.BANK_FEED_ALLOWED_PROVIDERS ?? "")
    .split(",").map(value => value.trim().toLowerCase()).filter(Boolean));
  if (!allowedProviders.has(providerCode)) {
    throw new HttpError(503, "BANK_FEED_PROVIDER_NOT_ENABLED", "This bank data provider has not passed configuration and contract approval.");
  }
  const providerConnectionRef = boundedString(body.providerConnectionRef, "providerConnectionRef");
  const providerAccountRef = boundedString(body.providerAccountRef, "providerAccountRef");
  const consentReference = boundedString(body.consentReference, "consentReference");
  if (!Array.isArray(body.consentScopes) || !body.consentScopes.includes("accounts") || !body.consentScopes.includes("transactions")) {
    throw new HttpError(400, "BANK_FEED_CONSENT_SCOPE_REQUIRED", "The customer must authorize both accounts and transactions.");
  }
  const consentGrantedAt = typeof body.consentGrantedAt === "string" ? new Date(body.consentGrantedAt) : new Date(Number.NaN);
  if (!Number.isFinite(consentGrantedAt.getTime()) || consentGrantedAt.getTime() > Date.now() + 60_000) {
    throw new HttpError(400, "BANK_FEED_CONSENT_INVALID", "A valid customer consent timestamp is required.");
  }
  const consentExpiresAt = body.consentExpiresAt == null ? null : new Date(String(body.consentExpiresAt));
  if (consentExpiresAt && (!Number.isFinite(consentExpiresAt.getTime()) || consentExpiresAt.getTime() <= Date.now())) {
    throw new HttpError(400, "BANK_FEED_CONSENT_EXPIRED", "The provider consent is already expired.");
  }

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await organizationContext(tx, organizationId, auth.subject);
    const perms = await permissions(tx);
    if (perms.canManageAccounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.manage permission is required.");
    }
    assertEntityScope(context, perms, legalEntityId);
    const accounts = await tx.unsafe(
      "SELECT id,legal_entity_id,verification_status FROM treasury.bank_accounts " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
      [organizationId, bankAccountId]
    );
    const account = accounts[0];
    if (!account || String(account.legal_entity_id) !== legalEntityId) {
      throw new HttpError(404, "BANK_ACCOUNT_NOT_FOUND", "The bank account was not found in this legal entity.");
    }
    if (account.verification_status !== "verified") {
      throw new HttpError(409, "BANK_ACCOUNT_NOT_VERIFIED", "Verify the bank account before connecting an automatic feed.");
    }
    const rows = await tx.unsafe(
      "INSERT INTO treasury.bank_data_connections " +
      "(organization_id,legal_entity_id,bank_account_id,provider_code,provider_connection_ref,provider_account_ref," +
      "consent_reference,consent_scopes,consent_granted_at,consent_expires_at,connection_status,created_by) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,$7,$8::text[],$9::timestamptz,$10::timestamptz,'awaiting_first_sync',$11::uuid) " +
      "RETURNING id,connection_status,provider_code,created_at",
      [organizationId, legalEntityId, bankAccountId, providerCode, providerConnectionRef, providerAccountRef,
        consentReference, ["accounts", "transactions"], consentGrantedAt.toISOString(),
        consentExpiresAt?.toISOString() ?? null, String(context.user_id)]
    );
    const connection = rows[0];
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'treasury.bank_feed_connection.registered','bank_feed_connection',$3::uuid,$4::uuid,$5::jsonb)",
      [organizationId, String(context.user_id), String(connection.id), traceId,
        JSON.stringify({ providerCode, bankAccountId, legalEntityId, consentScopes: ["accounts", "transactions"] })]
    );
    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) " +
      "VALUES ($1::uuid,'bank_feed_connection',$2::uuid,'treasury.bank_feed_connection.registered',$3::jsonb,now(),0)",
      [organizationId, String(connection.id), JSON.stringify({ connectionId: connection.id, providerCode, bankAccountId })]
    );
    return connection;
  });
  return Response.json({
    organizationId,
    connection: result,
    firstSyncStatus: "awaiting_first_sync",
    credentialPolicy: "No bank credentials or provider access tokens are stored by Accountant OS."
  }, { status: 201, headers: { "Cache-Control": "no-store" } });
}

export async function listBankFeedConnections(
  request: Request, env: Env, orgId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const url = new URL(request.url);
  const legalEntityId = assertUuid(url.searchParams.get("legalEntityId") ?? "");
  const rows = await getDb(env).begin(async (tx: any) => {
    const context = await organizationContext(tx, organizationId, auth.subject);
    const perms = await permissions(tx);
    if (perms.canReadAll !== true && perms.canReadOwn !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Legal entity read permission is required.");
    }
    assertEntityScope(context, perms, legalEntityId);
    return tx.unsafe(
      "SELECT c.id,c.legal_entity_id,c.bank_account_id,c.provider_code,c.connection_status," +
      "c.consent_granted_at,c.consent_expires_at,c.last_event_at,c.last_successful_sync_at," +
      "c.failure_count,c.created_at,b.bank_name,b.account_reference_masked,b.currency_code " +
      "FROM treasury.bank_data_connections c " +
      "JOIN treasury.bank_accounts b ON b.organization_id=c.organization_id AND b.id=c.bank_account_id " +
      "WHERE c.organization_id=$1::uuid AND c.legal_entity_id=$2::uuid " +
      "ORDER BY c.created_at DESC",
      [organizationId, legalEntityId]
    );
  });
  return Response.json({ organizationId, legalEntityId, connections: rows }, {
    headers: { "Cache-Control": "no-store" }
  });
}

/** Accepts normalized push events from a separately authorized banking-data provider. */
export async function ingestBankFeedWebhook(
  request: Request, env: Env, providerCodeRaw: string
): Promise<Response> {
  const providerCode = providerCodeRaw.trim().toLowerCase();
  if (!/^[a-z0-9][a-z0-9_-]{1,39}$/.test(providerCode)) {
    throw new HttpError(400, "INVALID_BANK_FEED_PROVIDER", "The provider code is invalid.");
  }
  const allowedProviders = new Set((env.BANK_FEED_ALLOWED_PROVIDERS ?? "")
    .split(",").map(value => value.trim().toLowerCase()).filter(Boolean));
  if (!allowedProviders.has(providerCode)) {
    throw new HttpError(404, "BANK_FEED_PROVIDER_NOT_FOUND", "The provider is not enabled.");
  }
  const secret = env.BANK_FEED_WEBHOOK_SECRET?.trim() ?? "";
  if (!secret) throw new HttpError(503, "BANK_FEED_WEBHOOK_NOT_CONFIGURED", "The provider webhook secret is not configured.");
  const rawBody = await request.text();
  if (new TextEncoder().encode(rawBody).byteLength > 2_000_000) {
    throw new HttpError(413, "BANK_FEED_EVENT_TOO_LARGE", "The webhook event exceeds 2 MB.");
  }
  const signature = request.headers.get("x-bank-feed-signature");
  if (!await verifyBankFeedSignature(rawBody, signature, secret)) {
    throw new HttpError(401, "BANK_FEED_SIGNATURE_INVALID", "The provider event signature is invalid or expired.");
  }
  let parsed: NormalizedBankFeedEvent;
  try { parsed = parseNormalizedBankFeedEvent(JSON.parse(rawBody)); }
  catch (error) {
    if (error instanceof HttpError) throw error;
    throw new HttpError(400, "INVALID_BANK_FEED_EVENT", "The provider event is not valid JSON.");
  }
  const payloadHash = await sha256(rawBody);
  const transactions = await Promise.all(parsed.transactions.map(async movement => ({
    ...movement,
    dedupeKey: await sha256(`${providerCode}|${parsed.connectionRef}|${movement.providerTransactionId}`)
  })));
  let result: any;
  try {
    const rows = await getDb(env).unsafe(
      "SELECT treasury.ingest_bank_feed_webhook(" +
      "$1,$2,$3,$4,$5,$6,$7::date,$8::date,$9,$10::numeric,$11::numeric,$12::jsonb) AS result",
      [providerCode, parsed.connectionRef, parsed.accountRef, parsed.eventId, parsed.eventType,
        payloadHash, parsed.periodStart, parsed.periodEnd, parsed.currencyCode,
        parsed.openingBalance, parsed.closingBalance, JSON.stringify(transactions)]
    );
    result = rows[0]?.result;
    if (!result) throw new Error("No ingestion result");
  } catch {
    throw new HttpError(409, "BANK_FEED_EVENT_REJECTED", "The event could not be linked to an active, consented and verified bank account.");
  }
  return Response.json({ accepted: true, providerCode, ...result }, {
    status: result.duplicate ? 200 : 202,
    headers: { "Cache-Control": "no-store" }
  });
}

export async function revokeBankFeedConnection(
  request: Request, env: Env, orgId: string, connectionIdRaw: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const connectionId = assertUuid(connectionIdRaw);
  const result = await getDb(env).begin(async (tx: any) => {
    const context = await organizationContext(tx, organizationId, auth.subject);
    const perms = await permissions(tx);
    if (perms.canManageAccounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.manage permission is required.");
    }
    const rows = await tx.unsafe(
      "UPDATE treasury.bank_data_connections SET connection_status='revoked',revoked_at=COALESCE(revoked_at,now()),updated_at=now() " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid AND connection_status IN ('awaiting_first_sync','active','reauthorization_required','paused') " +
      "RETURNING id,legal_entity_id,bank_account_id,provider_code,connection_status,revoked_at",
      [organizationId, connectionId]
    );
    const connection = rows[0];
    if (!connection) throw new HttpError(404, "BANK_FEED_CONNECTION_NOT_FOUND", "An active bank feed connection was not found.");
    assertEntityScope(context, perms, String(connection.legal_entity_id));
    await tx.unsafe(
      "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
      "VALUES ($1::uuid,'user',$2,'treasury.bank_feed_connection.revoked','bank_feed_connection',$3::uuid,$4::uuid,$5::jsonb)",
      [organizationId, String(context.user_id), connectionId, traceId,
        JSON.stringify({ providerCode: connection.provider_code, bankAccountId: connection.bank_account_id })]
    );
    await tx.unsafe(
      "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) " +
      "VALUES ($1::uuid,'bank_feed_connection',$2::uuid,'treasury.bank_feed_connection.revoked',$3::jsonb,now(),0)",
      [organizationId, connectionId, JSON.stringify({ connectionId, providerCode: connection.provider_code })]
    );
    return connection;
  });
  return Response.json({
    organizationId,
    connection: result,
    providerRevocation: "A provider-specific revocation adapter must also disable provider access; local ingestion is blocked immediately."
  }, { headers: { "Cache-Control": "no-store" } });
}
