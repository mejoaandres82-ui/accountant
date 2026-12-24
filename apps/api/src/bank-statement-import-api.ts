import { authenticate } from "./auth";
import { assertUuid, getDb } from "./db";
import { decimalToMinorUnits, parseBankStatementCsv, validateStatementBalances } from "./bank-statement-csv";
import { HttpError } from "./errors";
import { parseBankAccountRegistration, parseBankAccountVerification } from "./bank-account-lifecycle";
import { reconcileBankLedger, type ReconciliationRow } from "./bank-reconciliation";
import type { Env } from "./types";

type RequestContext = { user_id: string; scopes?: unknown };
type PermissionSet = {
  canReadAll?: boolean;
  canReadOwn?: boolean;
  canPropose?: boolean;
  canReview?: boolean;
  canApprove?: boolean;
  canManageAccounts?: boolean;
  canVerifyAccounts?: boolean;
};

function asObject(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_REQUEST", "A JSON object is required.");
  }
  return value as Record<string, unknown>;
}

async function requestBody(request: Request, limit = 2_750_000): Promise<Record<string, unknown>> {
  const raw = await request.text();
  if (raw.length > limit) throw new HttpError(413, "BODY_TOO_LARGE", "The request exceeds the allowed size.");
  try { return asObject(JSON.parse(raw)); }
  catch (error) {
    if (error instanceof HttpError) throw error;
    throw new HttpError(400, "INVALID_JSON", "A valid JSON request body is required.");
  }
}

async function contextFor(tx: any, organizationId: string, subject: string): Promise<RequestContext> {
  const rows = await tx.unsafe(
    "SELECT * FROM platform.establish_request_context($1::uuid,$2)",
    [organizationId, subject]
  );
  const context = rows[0] as RequestContext | undefined;
  if (!context) throw new HttpError(403, "MEMBERSHIP_REQUIRED", "An active organization membership is required.");
  return context;
}

async function permissionsFor(tx: any): Promise<PermissionSet> {
  const rows = await tx.unsafe(
    "SELECT platform.has_permission('legal_entity.read') AS \"canReadAll\"," +
    "platform.has_permission('legal_entity.read_own') AS \"canReadOwn\"," +
    "platform.has_permission('journal.propose') AS \"canPropose\"," +
    "platform.has_permission('decision.review') AS \"canReview\"," +
    "platform.has_permission('decision.approve') AS \"canApprove\"," +
    "platform.has_permission('treasury.account.manage') AS \"canManageAccounts\"," +
    "platform.has_permission('treasury.account.verify') AS \"canVerifyAccounts\""
  );
  return (rows[0] ?? {}) as PermissionSet;
}

function assertEntityScope(context: RequestContext, permissions: PermissionSet, legalEntityId: string): void {
  if (permissions.canReadAll === true) return;
  const scopes = context.scopes && typeof context.scopes === "object"
    ? context.scopes as Record<string, unknown>
    : {};
  const allowed = Array.isArray(scopes.legalEntityIds)
    && scopes.legalEntityIds.some(value =>
      typeof value === "string" && value.toLowerCase() === legalEntityId.toLowerCase());
  if (permissions.canReadOwn !== true || !allowed) {
    throw new HttpError(403, "LEGAL_ENTITY_SCOPE_REQUIRED", "The legal entity is outside your assigned scope.");
  }
}

async function digest(value: string): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, "0")).join("");
}

function safeFileName(value: unknown): string {
  const raw = typeof value === "string" ? value.trim() : "bank-statement.csv";
  const leaf = raw.replace(/\\/g, "/").split("/").pop() ?? "bank-statement.csv";
  const cleaned = leaf.normalize("NFKC").replace(/[^a-zA-Z0-9._-]/g, "_").slice(0, 180);
  if (!cleaned || !cleaned.toLocaleLowerCase("en-US").endsWith(".csv")) {
    throw new HttpError(400, "CSV_FILE_NAME_INVALID", "The statement file must have a .csv filename.");
  }
  return cleaned;
}

function amountToDecimal(minorValue: string, currency: string): string {
  const zeroDecimal = new Set(["JPY", "KRW", "CLP", "VND"]);
  const threeDecimal = new Set(["KWD", "BHD", "JOD", "OMR", "TND"]);
  const digits = zeroDecimal.has(currency) ? 0 : threeDecimal.has(currency) ? 3 : 2;
  const minor = BigInt(minorValue);
  const negative = minor < 0n;
  const absolute = negative ? -minor : minor;
  const factor = 10n ** BigInt(digits);
  const whole = absolute / factor;
  const fraction = absolute % factor;
  return (negative ? "-" : "") + whole.toString() +
    (digits ? "." + fraction.toString().padStart(digits, "0") : "");
}

function uuid(): string {
  return crypto.randomUUID();
}

function responseJson(payload: unknown, status = 200): Response {
  return Response.json(payload, { status, headers: { "Cache-Control": "no-store" } });
}

async function writeAudit(
  tx: any, organizationId: string, actorId: string, action: string,
  resourceType: string, resourceId: string, traceId: string, metadata: Record<string, unknown>
): Promise<void> {
  await tx.unsafe(
    "INSERT INTO audit.audit_events (organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata) " +
    "VALUES ($1::uuid,'user',$2,$3,$4,$5::uuid,$6::uuid,$7::jsonb)",
    [organizationId, actorId, action, resourceType, resourceId, traceId, JSON.stringify(metadata)]
  );
}

async function writeOutbox(
  tx: any, organizationId: string, aggregateType: string, aggregateId: string,
  eventType: string, payload: Record<string, unknown>
): Promise<void> {
  await tx.unsafe(
    "INSERT INTO integrations.outbox_events (organization_id,aggregate_type,aggregate_id,event_type,payload,occurred_at,attempt_count) " +
    "VALUES ($1::uuid,$2,$3::uuid,$4,$5::jsonb,now(),0)",
    [organizationId, aggregateType, aggregateId, eventType, JSON.stringify(payload)]
  );
}

export async function listBankAccounts(
  request: Request, env: Env, orgId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const url = new URL(request.url);
  const legalEntityRaw = url.searchParams.get("legalEntityId");
  if (!legalEntityRaw) throw new HttpError(400, "LEGAL_ENTITY_REQUIRED", "A legal entity is required.");
  const legalEntityId = assertUuid(legalEntityRaw);

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canReadAll !== true && permissions.canReadOwn !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Legal entity read permission is required.");
    }
    assertEntityScope(context, permissions, legalEntityId);
    const entities = await tx.unsafe(
      "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid AND status='active'",
      [organizationId, legalEntityId]
    );
    if (!entities.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The active legal entity was not found.");

    const bankAccounts = await tx.unsafe(
      "SELECT b.id,b.bank_name,b.account_reference_masked,b.currency_code,b.verification_status,b.created_by," +
      "m.id AS mapping_id,m.ledger_account_id,m.reference_mode,c.account_code,c.account_name " +
      "FROM treasury.bank_accounts b " +
      "LEFT JOIN treasury.bank_account_ledger_mappings m ON m.organization_id=b.organization_id " +
      "AND m.bank_account_id=b.id AND m.status='active' " +
      "LEFT JOIN accounting.chart_accounts c ON c.organization_id=m.organization_id AND c.id=m.ledger_account_id " +
      "WHERE b.organization_id=$1::uuid AND b.legal_entity_id=$2::uuid " +
      "ORDER BY b.bank_name,b.account_reference_masked",
      [organizationId, legalEntityId]
    );
    const ledgerAccounts = await tx.unsafe(
      "SELECT id,account_code,account_name,account_type,normal_balance " +
      "FROM accounting.chart_accounts WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid " +
      "AND allow_posting=true AND effective_from<=CURRENT_DATE AND (effective_to IS NULL OR effective_to>=CURRENT_DATE) " +
      "ORDER BY account_code",
      [organizationId, legalEntityId]
    );
    return {
      bankAccounts,
      ledgerAccounts,
      canConfigureMapping: permissions.canPropose === true,
      canCreateBankAccount: permissions.canManageAccounts === true,
      canVerifyBankAccount: permissions.canVerifyAccounts === true,
      currentUserId: String(context.user_id)
    };
  });
  return responseJson({ organizationId, legalEntityId, ...result });
}

export async function createBankAccount(
  request: Request, env: Env, orgId: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const body = await requestBody(request, 32_000);
  const input = parseBankAccountRegistration(body);

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canManageAccounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.manage permission is required.");
    }
    assertEntityScope(context, permissions, input.legalEntityId);
    const entities = await tx.unsafe(
      "SELECT id FROM tenancy.legal_entities WHERE organization_id=$1::uuid AND id=$2::uuid AND status='active'",
      [organizationId, input.legalEntityId]
    );
    if (!entities.length) throw new HttpError(404, "LEGAL_ENTITY_NOT_FOUND", "The active legal entity was not found.");

    const duplicateRows = await tx.unsafe(
      "SELECT id,verification_status FROM treasury.bank_accounts " +
      "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND lower(bank_name)=lower($3) " +
      "AND account_reference_masked=$4 AND currency_code=$5 AND verification_status<>'blocked' LIMIT 1",
      [organizationId, input.legalEntityId, input.bankName, input.accountReferenceMasked, input.currencyCode]
    );
    if (duplicateRows.length) {
      throw new HttpError(409, "BANK_ACCOUNT_ALREADY_REGISTERED", "This masked bank account is already registered for the legal entity.");
    }

    const accountId = uuid();
    const inserted = await tx.unsafe(
      "INSERT INTO treasury.bank_accounts " +
      "(id,organization_id,legal_entity_id,bank_name,account_reference_masked,currency_code,verification_status,effective_from,created_by) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,'unverified',$7::date,$8::uuid) " +
      "RETURNING id,bank_name,account_reference_masked,currency_code,verification_status,effective_from,created_by",
      [accountId, organizationId, input.legalEntityId, input.bankName, input.accountReferenceMasked,
        input.currencyCode, input.effectiveFrom, String(context.user_id)]
    );
    await writeAudit(tx, organizationId, String(context.user_id), "treasury.bank_account.registered",
      "bank_account", accountId, traceId, {
        legalEntityId: input.legalEntityId,
        bankName: input.bankName,
        accountReferenceMasked: input.accountReferenceMasked,
        currencyCode: input.currencyCode,
        verificationStatus: "unverified"
      });
    await writeOutbox(tx, organizationId, "bank_account", accountId,
      "treasury.bank_account.registered", {
        bankAccountId: accountId,
        legalEntityId: input.legalEntityId,
        verificationStatus: "unverified"
      });
    return inserted[0];
  });

  return responseJson({
    bankAccount: result,
    message: "Bank account registered as unverified. A different authorized reviewer must verify it before statement import."
  }, 201);
}

export async function verifyBankAccount(
  request: Request, env: Env, orgId: string, bankAccountIdRaw: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const bankAccountId = assertUuid(bankAccountIdRaw);
  const body = await requestBody(request, 32_000);
  const input = parseBankAccountVerification(body);

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canVerifyAccounts !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The treasury.account.verify permission is required.");
    }
    const rows = await tx.unsafe(
      "SELECT id,legal_entity_id,created_by,verification_status FROM treasury.bank_accounts " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
      [organizationId, bankAccountId]
    );
    const account = rows[0];
    if (!account) throw new HttpError(404, "BANK_ACCOUNT_NOT_FOUND", "The bank account was not found.");
    assertEntityScope(context, permissions, String(account.legal_entity_id));
    if (account.verification_status !== "unverified") {
      throw new HttpError(409, "BANK_ACCOUNT_NOT_PENDING_VERIFICATION", "Only unverified bank accounts can be verified.");
    }
    if (account.created_by && String(account.created_by) === String(context.user_id)) {
      throw new HttpError(403, "SELF_VERIFICATION_PROHIBITED", "The user who registered this bank account cannot verify it.");
    }
    if (input.sourceReferenceId) {
      const evidence = await tx.unsafe(
        "SELECT id FROM documents.external_references " +
        "WHERE organization_id=$1::uuid AND id=$2::uuid AND legal_entity_id=$3::uuid " +
        "AND document_type='bank_statement' AND status IN ('pending_review','accepted')",
        [organizationId, input.sourceReferenceId, String(account.legal_entity_id)]
      );
      if (!evidence.length) {
        throw new HttpError(404, "BANK_VERIFICATION_EVIDENCE_NOT_FOUND", "The bank statement evidence reference was not found for this legal entity.");
      }
    }

    await tx.unsafe(
      "INSERT INTO treasury.bank_account_verification_events " +
      "(organization_id,bank_account_id,actor_id,decision,verification_method,review_note,source_reference_id) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,'verified',$4,$5,$6::uuid)",
      [organizationId, bankAccountId, String(context.user_id), input.verificationMethod,
        input.reviewNote, input.sourceReferenceId]
    );
    const updated = await tx.unsafe(
      "UPDATE treasury.bank_accounts SET verification_status='verified' " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid AND verification_status='unverified' " +
      "RETURNING id,bank_name,account_reference_masked,currency_code,verification_status",
      [organizationId, bankAccountId]
    );
    if (!updated.length) throw new HttpError(409, "BANK_ACCOUNT_VERIFICATION_CONFLICT", "The bank account verification state changed.");
    await writeAudit(tx, organizationId, String(context.user_id), "treasury.bank_account.verified",
      "bank_account", bankAccountId, traceId, {
        verificationMethod: input.verificationMethod,
        sourceReferenceId: input.sourceReferenceId,
        note: input.reviewNote
      });
    await writeOutbox(tx, organizationId, "bank_account", bankAccountId,
      "treasury.bank_account.verified", {
        bankAccountId,
        legalEntityId: String(account.legal_entity_id),
        verificationMethod: input.verificationMethod
      });
    return updated[0];
  });

  return responseJson({
    bankAccount: result,
    message: "Bank account verification was recorded. Statement imports are now enabled."
  });
}

export async function setBankAccountLedgerMapping(
  request: Request, env: Env, orgId: string, bankAccountIdRaw: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const bankAccountId = assertUuid(bankAccountIdRaw);
  const body = await requestBody(request, 32_000);
  if (typeof body.ledgerAccountId !== "string") {
    throw new HttpError(400, "LEDGER_ACCOUNT_REQUIRED", "Choose a ledger account.");
  }
  const ledgerAccountId = assertUuid(body.ledgerAccountId);
  const referenceMode = body.referenceMode === "entry_number" ? "entry_number" : body.referenceMode === "transaction_number" ? "transaction_number" : null;
  if (!referenceMode) throw new HttpError(400, "REFERENCE_MODE_INVALID", "Choose transaction_number or entry_number.");

  const mapping = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canPropose !== true) throw new HttpError(403, "PERMISSION_DENIED", "The journal.propose permission is required to configure a ledger mapping.");
    const bankRows = await tx.unsafe(
      "SELECT id,legal_entity_id,verification_status FROM treasury.bank_accounts " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid FOR UPDATE",
      [organizationId, bankAccountId]
    );
    const bankAccount = bankRows[0];
    if (!bankAccount) throw new HttpError(404, "BANK_ACCOUNT_NOT_FOUND", "The bank account was not found.");
    assertEntityScope(context, permissions, String(bankAccount.legal_entity_id));
    if (bankAccount.verification_status !== "verified") {
      throw new HttpError(409, "BANK_ACCOUNT_NOT_VERIFIED", "Only verified bank accounts can be mapped for statement import.");
    }
    const ledgerRows = await tx.unsafe(
      "SELECT id,account_code,account_name FROM accounting.chart_accounts " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid AND legal_entity_id=$3::uuid " +
      "AND allow_posting=true AND effective_from<=CURRENT_DATE AND (effective_to IS NULL OR effective_to>=CURRENT_DATE)",
      [organizationId, ledgerAccountId, String(bankAccount.legal_entity_id)]
    );
    if (!ledgerRows.length) {
      throw new HttpError(404, "LEDGER_ACCOUNT_NOT_FOUND", "Choose an active posting account from the same legal entity.");
    }
    const priorMappings = await tx.unsafe(
      "SELECT id,effective_from::text,status FROM treasury.bank_account_ledger_mappings " +
      "WHERE organization_id=$1::uuid AND bank_account_id=$2::uuid ORDER BY effective_from DESC LIMIT 1 FOR UPDATE",
      [organizationId, bankAccountId]
    );
    const requestedEffectiveFrom = typeof body.effectiveFrom === "string" ? body.effectiveFrom.trim() : "";
    const effectiveFrom = requestedEffectiveFrom || (priorMappings.length ? new Date().toISOString().slice(0, 10) : "1900-01-01");
    if (!/^\d{4}-\d{2}-\d{2}$/.test(effectiveFrom)) {
      throw new HttpError(400, "MAPPING_EFFECTIVE_DATE_INVALID", "Use an effective date in YYYY-MM-DD format.");
    }
    const activeMappings = await tx.unsafe(
      "SELECT id,effective_from::text FROM treasury.bank_account_ledger_mappings " +
      "WHERE organization_id=$1::uuid AND bank_account_id=$2::uuid AND status='active' FOR UPDATE",
      [organizationId, bankAccountId]
    );
    if (activeMappings.length > 1) throw new HttpError(409, "LEDGER_MAPPING_AMBIGUOUS", "More than one active mapping exists.");
    if (activeMappings.length && effectiveFrom <= String(activeMappings[0].effective_from).slice(0, 10)) {
      throw new HttpError(409, "MAPPING_EFFECTIVE_DATE_CONFLICT", "A replacement mapping must start after the current mapping's effective date.");
    }
    await tx.unsafe(
      "UPDATE treasury.bank_account_ledger_mappings SET status='retired',effective_to=($3::date - 1),updated_at=now() " +
      "WHERE organization_id=$1::uuid AND bank_account_id=$2::uuid AND status='active'",
      [organizationId, bankAccountId, effectiveFrom]
    );
    const inserted = await tx.unsafe(
      "INSERT INTO treasury.bank_account_ledger_mappings " +
      "(organization_id,legal_entity_id,bank_account_id,ledger_account_id,reference_mode,status,effective_from,created_by) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,$4::uuid,$5,'active',$6::date,$7::uuid) " +
      "RETURNING id,bank_account_id,ledger_account_id,reference_mode,effective_from",
      [organizationId, String(bankAccount.legal_entity_id), bankAccountId, ledgerAccountId, referenceMode,
        effectiveFrom, String(context.user_id)]
    );
    await writeAudit(tx, organizationId, String(context.user_id), "treasury.bank_account_ledger_mapping.updated",
      "bank_account_ledger_mapping", String(inserted[0].id), traceId,
      { bankAccountId, ledgerAccountId, referenceMode });
    await writeOutbox(tx, organizationId, "bank_account_ledger_mapping", String(inserted[0].id),
      "treasury.bank_account_ledger_mapping.updated", { bankAccountId, ledgerAccountId, referenceMode });
    return inserted[0];
  });
  return responseJson({ mapping, message: "Ledger account mapping saved. No journal entry was created or changed." });
}

export async function importBankStatementCsv(
  request: Request, env: Env, orgId: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const body = await requestBody(request);
  if (typeof body.bankAccountId !== "string" || typeof body.legalEntityId !== "string") {
    throw new HttpError(400, "BANK_ACCOUNT_AND_ENTITY_REQUIRED", "A bank account and legal entity are required.");
  }
  const bankAccountId = assertUuid(body.bankAccountId);
  const legalEntityId = assertUuid(body.legalEntityId);
  const periodCode = typeof body.periodCode === "string" ? body.periodCode.trim() : "";
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(periodCode)) {
    throw new HttpError(400, "INVALID_PERIOD", "Choose an accounting period in YYYY-MM format.");
  }
  const csvContent = typeof body.csvContent === "string" ? body.csvContent : "";
  if (!csvContent || csvContent.length > 2_000_000) {
    throw new HttpError(413, "CSV_SIZE_INVALID", "Provide a CSV file between 1 byte and 2 MB.");
  }
  const fileName = safeFileName(body.fileName);
  const fileHash = await digest(csvContent);
  const sourceReferenceId = typeof body.sourceReferenceId === "string" && body.sourceReferenceId.trim()
    ? assertUuid(body.sourceReferenceId)
    : null;

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canPropose !== true) throw new HttpError(403, "PERMISSION_DENIED", "The journal.propose permission is required to import a statement.");
    assertEntityScope(context, permissions, legalEntityId);

    const bankRows = await tx.unsafe(
      "SELECT id,legal_entity_id,currency_code,verification_status FROM treasury.bank_accounts " +
      "WHERE organization_id=$1::uuid AND id=$2::uuid",
      [organizationId, bankAccountId]
    );
    const bankAccount = bankRows[0];
    if (!bankAccount || String(bankAccount.legal_entity_id) !== legalEntityId) {
      throw new HttpError(404, "BANK_ACCOUNT_NOT_FOUND", "The bank account was not found in this legal entity.");
    }
    if (bankAccount.verification_status !== "verified") {
      throw new HttpError(409, "BANK_ACCOUNT_NOT_VERIFIED", "Verify the bank account before importing statements.");
    }
    const currency = String(bankAccount.currency_code).trim();
    const parsed = parseBankStatementCsv(csvContent, currency);
    const balances = validateStatementBalances(
      parsed, String(body.openingBalance ?? ""), String(body.closingBalance ?? "")
    );
    const openingBalance = balances.openingBalance;
    const closingBalance = balances.closingBalance;

    const mappingRows = await tx.unsafe(
      "SELECT id,ledger_account_id,reference_mode FROM treasury.bank_account_ledger_mappings " +
      "WHERE organization_id=$1::uuid AND bank_account_id=$2::uuid AND legal_entity_id=$3::uuid " +
      "AND effective_from<=$4::date AND (effective_to IS NULL OR effective_to>=$5::date) " +
      "ORDER BY effective_from DESC LIMIT 2",
      [organizationId, bankAccountId, legalEntityId, parsed.periodEnd, parsed.periodStart]
    );
    if (!mappingRows.length) throw new HttpError(409, "LEDGER_MAPPING_REQUIRED", "Map this bank account to a ledger account before importing.");
    if (mappingRows.length > 1) throw new HttpError(409, "LEDGER_MAPPING_AMBIGUOUS", "More than one active ledger mapping overlaps this statement period.");
    const mapping = mappingRows[0];

    const periodRows = await tx.unsafe(
      "SELECT id,status,starts_on::text,ends_on::text FROM config.accounting_periods " +
      "WHERE organization_id=$1::uuid AND legal_entity_id=$2::uuid AND period_code=$3",
      [organizationId, legalEntityId, periodCode]
    );
    if (!periodRows.length) throw new HttpError(404, "ACCOUNTING_PERIOD_NOT_FOUND", "The accounting period does not exist for this legal entity.");
    if (periodRows.length > 1) throw new HttpError(409, "ACCOUNTING_PERIOD_AMBIGUOUS", "More than one accounting period exists for this entity and code.");
    if (periodRows[0].status === "closed") throw new HttpError(409, "ACCOUNTING_PERIOD_CLOSED", "A closed accounting period cannot be reconciled.");
    if (parsed.periodStart < String(periodRows[0].starts_on).slice(0, 10) ||
        parsed.periodEnd > String(periodRows[0].ends_on).slice(0, 10)) {
      throw new HttpError(400, "STATEMENT_OUTSIDE_PERIOD", "The statement dates must fall entirely inside the selected accounting period.");
    }

    if (sourceReferenceId) {
      const sourceRows = await tx.unsafe(
        "SELECT id FROM documents.external_references WHERE organization_id=$1::uuid AND id=$2::uuid " +
        "AND legal_entity_id=$3::uuid AND document_type='bank_statement' AND status<>'archived'",
        [organizationId, sourceReferenceId, legalEntityId]
      );
      if (!sourceRows.length) throw new HttpError(404, "SOURCE_REFERENCE_NOT_FOUND", "The customer-managed bank statement reference was not found.");
    }

    const batchId = uuid();
    const batchRows = await tx.unsafe(
      "INSERT INTO treasury.bank_statement_batches " +
      "(id,organization_id,legal_entity_id,bank_account_id,source_document_id,source_reference_id,source_sha256,source_file_name," +
      "statement_period_start,statement_period_end,opening_balance,closing_balance,currency_code,row_count,import_status) " +
      "VALUES ($1::uuid,$2::uuid,$3::uuid,$4::uuid,NULL,$5::uuid,$6,$7,$8::date,$9::date,$10::numeric,$11::numeric,$12,$13,'imported') " +
      "ON CONFLICT (organization_id,bank_account_id,source_sha256) WHERE source_sha256 IS NOT NULL DO NOTHING " +
      "RETURNING id,row_count",
      [batchId, organizationId, legalEntityId, bankAccountId, sourceReferenceId, fileHash, fileName,
        parsed.periodStart, parsed.periodEnd, openingBalance, closingBalance, currency, parsed.totalRows]
    );
    if (!batchRows.length) {
      const existing = await tx.unsafe(
        "SELECT id,row_count,import_status,created_at FROM treasury.bank_statement_batches " +
        "WHERE organization_id=$1::uuid AND bank_account_id=$2::uuid AND source_sha256=$3",
        [organizationId, bankAccountId, fileHash]
      );
      if (!existing.length) throw new HttpError(409, "STATEMENT_IMPORT_CONFLICT", "The statement import already exists but cannot be retrieved.");
      const counts = await tx.unsafe(
        "SELECT count(*)::integer AS movement_count FROM treasury.bank_transactions WHERE organization_id=$1::uuid AND source_batch_id=$2::uuid",
        [organizationId, String(existing[0].id)]
      );
      return {
        duplicate: true,
        batchId: String(existing[0].id),
        importedMovements: Number(counts[0]?.movement_count ?? 0),
        sourceSha256: fileHash,
        fileName,
        message: "This exact statement file was already imported for the selected bank account."
      };
    }

    const movements = await Promise.all(parsed.rows.map(async movement => ({
      id: uuid(),
      external_reference: movement.reference.startsWith("__NO_REFERENCE_ROW_") ? null : movement.reference,
      booking_date: movement.bookingDate,
      amount: movement.amount,
      currency_code: movement.currency,
      description: movement.description,
      source_batch_id: batchId,
      dedupe_key: fileHash + ":" + movement.rowNumber,
      match_status: "unmatched"
    })));
    await tx.unsafe(
      "INSERT INTO treasury.bank_transactions " +
      "(id,organization_id,bank_account_id,external_reference,booking_date,amount,currency_code,description,source_batch_id,dedupe_key,match_status) " +
      "SELECT x.id,$1::uuid,$2::uuid,x.external_reference,x.booking_date,x.amount,x.currency_code,x.description,x.source_batch_id,x.dedupe_key,x.match_status " +
      "FROM jsonb_to_recordset($3::jsonb) AS x(" +
      "id uuid,external_reference text,booking_date date,amount numeric,currency_code text,description text,source_batch_id uuid,dedupe_key text,match_status text) " +
      "ON CONFLICT (bank_account_id,dedupe_key) DO NOTHING",
      [organizationId, bankAccountId, JSON.stringify(movements)]
    );

    const bankRowsSaved = await tx.unsafe(
      "SELECT id,external_reference,booking_date,amount::text AS amount,currency_code,description " +
      "FROM treasury.bank_transactions WHERE organization_id=$1::uuid AND source_batch_id=$2::uuid ORDER BY booking_date,id",
      [organizationId, batchId]
    );
    const bankById = new Map<string, { amount: string; amountMinor: string; reference: string }>();
    const bankInput: ReconciliationRow[] = bankRowsSaved.map((row: any) => {
      const amount = decimalToMinorUnits(String(row.amount), currency);
      const reference = row.external_reference ? String(row.external_reference) : "__NO_REFERENCE_BANK_" + String(row.id);
      bankById.set(String(row.id), { amount: String(row.amount), amountMinor: amount.minor, reference });
      return { id: String(row.id), reference, currency: String(row.currency_code).trim(), amountMinor: amount.minor };
    });

    const referenceExpression = mapping.reference_mode === "entry_number" ? "je.entry_number" : "t.transaction_number";
    const ledgerRows = await tx.unsafe(
      "SELECT jl.id,(" + referenceExpression + ") AS reference,jl.currency_code," +
      "(jl.debit-jl.credit)::text AS signed_amount,je.transaction_id " +
      "FROM accounting.journal_lines jl " +
      "JOIN accounting.journal_entries je ON je.organization_id=jl.organization_id AND je.id=jl.journal_entry_id " +
      "JOIN operations.transactions t ON t.organization_id=je.organization_id AND t.id=je.transaction_id " +
      "WHERE jl.organization_id=$1::uuid AND je.legal_entity_id=$2::uuid AND je.period_id=$3::uuid " +
      "AND jl.account_id=$4::uuid AND jl.currency_code=$5 AND je.status='posted' " +
      "ORDER BY je.entry_date,je.entry_number,jl.line_no",
      [organizationId, legalEntityId, String(periodRows[0].id), String(mapping.ledger_account_id), currency]
    );

    let ledgerPrecisionIssues = 0;
    const ledgerById = new Map<string, { transactionId: string; amountMinor: string; reference: string }>();
    const ledgerInput: ReconciliationRow[] = [];
    for (const row of ledgerRows as any[]) {
      try {
        const amount = decimalToMinorUnits(String(row.signed_amount), currency);
        const reference = String(row.reference ?? "").trim() || "__NO_REFERENCE_LEDGER_" + String(row.id);
        ledgerById.set(String(row.id), { transactionId: String(row.transaction_id), amountMinor: amount.minor, reference });
        ledgerInput.push({ id: String(row.id), reference, currency: String(row.currency_code).trim(), amountMinor: amount.minor });
      } catch {
        ledgerPrecisionIssues++;
      }
    }

    const reconciliation = reconcileBankLedger(bankInput, ledgerInput);
    const matchingGroups = reconciliation.groups.filter(group =>
      group.status === "matched" && group.bankIds.length === 1 && group.ledgerIds.length === 1);
    const proposedMatches = matchingGroups.map(group => {
      const bankId = group.bankIds[0]!;
      const ledgerId = group.ledgerIds[0]!;
      const bank = bankById.get(bankId)!;
      const minor = BigInt(bank.amountMinor);
      const amount = amountToDecimal((minor < 0n ? -minor : minor).toString(), currency);
      return {
        id: uuid(),
        bank_transaction_id: bankId,
        transaction_id: ledgerById.get(ledgerId)!.transactionId,
        journal_line_id: ledgerId,
        matched_amount: amount,
        match_method: "exact_reference_currency_amount",
        confidence: "1.0000",
        status: "proposed"
      };
    });

    if (proposedMatches.length) {
      await tx.unsafe(
        "INSERT INTO treasury.reconciliation_matches " +
        "(id,organization_id,bank_transaction_id,transaction_id,journal_line_id,matched_amount,match_method,confidence,status) " +
        "SELECT x.id,$1::uuid,x.bank_transaction_id,x.transaction_id,x.journal_line_id,x.matched_amount," +
        "x.match_method,x.confidence,x.status " +
        "FROM jsonb_to_recordset($2::jsonb) AS x(" +
        "id uuid,bank_transaction_id uuid,transaction_id uuid,journal_line_id uuid,matched_amount numeric," +
        "match_method text,confidence numeric,status text) " +
        "ON CONFLICT (organization_id,bank_transaction_id,journal_line_id) WHERE status IN ('proposed','approved') DO NOTHING",
        [organizationId, JSON.stringify(proposedMatches)]
      );
    }

    const proposedBankIds = proposedMatches.map(match => match.bank_transaction_id);
    await tx.unsafe(
      "UPDATE treasury.bank_transactions SET match_status=CASE WHEN id=ANY($3::uuid[]) THEN 'proposed' ELSE 'review_required' END " +
      "WHERE organization_id=$1::uuid AND source_batch_id=$2::uuid",
      [organizationId, batchId, proposedBankIds]
    );

    await writeAudit(tx, organizationId, String(context.user_id), "treasury.bank_statement.imported",
      "bank_statement_batch", batchId, traceId, {
        bankAccountId, legalEntityId, periodCode, sourceSha256: fileHash,
        importedMovements: parsed.totalRows, proposedMatches: proposedMatches.length,
        reconciliationCounts: reconciliation.counts, ledgerPrecisionIssues
      });
    await writeOutbox(tx, organizationId, "bank_statement_batch", batchId,
      "treasury.bank_statement.imported", {
        batchId, bankAccountId, legalEntityId, periodCode,
        importedMovements: parsed.totalRows, proposedMatches: proposedMatches.length,
        requiresReview: reconciliation.requiresReview || ledgerPrecisionIssues > 0
      });

    return {
      duplicate: false,
      batchId,
      importedMovements: parsed.totalRows,
      sourceSha256: fileHash,
      fileName,
      periodStart: parsed.periodStart,
      periodEnd: parsed.periodEnd,
      balanceCheck: {
        verified: true,
        openingBalance: balances.openingBalance,
        movementTotal: balances.movementTotal,
        closingBalance: balances.closingBalance
      },
      reconciliation: {
        counts: reconciliation.counts,
        requiresReview: reconciliation.requiresReview || ledgerPrecisionIssues > 0,
        groups: reconciliation.groups
      },
      ledgerPrecisionIssues,
      proposedMatches: proposedMatches.length,
      postingAllowed: false,
      message: "Statement rows persisted and exact matches proposed for accountant review. No journal entry was created or posted."
    };
  });
  return responseJson({ organizationId, ...result }, result.duplicate ? 200 : 201);
}

export async function getBankStatementBatch(
  request: Request, env: Env, orgId: string, batchIdRaw: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const batchId = assertUuid(batchIdRaw);
  const result = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canReadAll !== true && permissions.canReadOwn !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "Legal entity read permission is required.");
    }
    const batches = await tx.unsafe(
      "SELECT id,legal_entity_id,bank_account_id,source_file_name,source_sha256,source_reference_id," +
      "statement_period_start,statement_period_end,opening_balance::text,closing_balance::text,currency_code,row_count,import_status,created_at " +
      "FROM treasury.bank_statement_batches WHERE organization_id=$1::uuid AND id=$2::uuid",
      [organizationId, batchId]
    );
    const batch = batches[0];
    if (!batch) throw new HttpError(404, "BANK_STATEMENT_BATCH_NOT_FOUND", "The statement batch was not found.");
    assertEntityScope(context, permissions, String(batch.legal_entity_id));
    const movements = await tx.unsafe(
      "SELECT bt.id,bt.external_reference,bt.booking_date,bt.amount::text,bt.currency_code,bt.description,bt.match_status," +
      "rm.id AS reconciliation_match_id,rm.status AS reconciliation_status,rm.matched_amount::text AS matched_amount " +
      "FROM treasury.bank_transactions bt " +
      "LEFT JOIN treasury.reconciliation_matches rm ON rm.organization_id=bt.organization_id AND rm.bank_transaction_id=bt.id " +
      "AND rm.status IN ('proposed','approved') " +
      "WHERE bt.organization_id=$1::uuid AND bt.source_batch_id=$2::uuid ORDER BY bt.booking_date,bt.id",
      [organizationId, batchId]
    );
    return { batch, movements };
  });
  return responseJson({ organizationId, ...result });
}

export async function reviewReconciliationMatch(
  request: Request, env: Env, orgId: string, matchIdRaw: string, traceId: string
): Promise<Response> {
  const auth = await authenticate(request, env);
  const organizationId = assertUuid(orgId);
  const matchId = assertUuid(matchIdRaw);
  const body = await requestBody(request, 32_000);
  const decision = body.decision;
  const note = typeof body.note === "string" ? body.note.trim() : null;
  if (decision !== "approve" && decision !== "reject") {
    throw new HttpError(400, "INVALID_DECISION", "Choose approve or reject.");
  }
  if (decision === "reject" && (!note || note.length < 5 || note.length > 1000)) {
    throw new HttpError(400, "REVIEW_NOTE_REQUIRED", "A rejection reason of 5–1,000 characters is required.");
  }

  const result = await getDb(env).begin(async (tx: any) => {
    const context = await contextFor(tx, organizationId, auth.subject);
    const permissions = await permissionsFor(tx);
    if (permissions.canReview !== true) throw new HttpError(403, "PERMISSION_DENIED", "The decision.review permission is required.");
    if (decision === "approve" && permissions.canApprove !== true) {
      throw new HttpError(403, "PERMISSION_DENIED", "The decision.approve permission is required to approve a match.");
    }
    const rows = await tx.unsafe(
      "SELECT rm.id,rm.bank_transaction_id,rm.journal_line_id,rm.status,ba.legal_entity_id " +
      "FROM treasury.reconciliation_matches rm " +
      "JOIN treasury.bank_transactions bt ON bt.organization_id=rm.organization_id AND bt.id=rm.bank_transaction_id " +
      "JOIN treasury.bank_accounts ba ON ba.organization_id=bt.organization_id AND ba.id=bt.bank_account_id " +
      "WHERE rm.organization_id=$1::uuid AND rm.id=$2::uuid FOR UPDATE OF rm",
      [organizationId, matchId]
    );
    const match = rows[0];
    if (!match) throw new HttpError(404, "RECONCILIATION_MATCH_NOT_FOUND", "The reconciliation match was not found.");
    assertEntityScope(context, permissions, String(match.legal_entity_id));
    if (match.status !== "proposed") throw new HttpError(409, "RECONCILIATION_MATCH_ALREADY_REVIEWED", "Only proposed matches can be reviewed.");
    const status = decision === "approve" ? "approved" : "reversed";
    await tx.unsafe(
      "UPDATE treasury.reconciliation_matches SET status=$3,approved_by=$4::uuid WHERE organization_id=$1::uuid AND id=$2::uuid",
      [organizationId, matchId, status, decision === "approve" ? String(context.user_id) : null]
    );
    await tx.unsafe(
      "UPDATE treasury.bank_transactions SET match_status=$3 WHERE organization_id=$1::uuid AND id=$2::uuid",
      [organizationId, String(match.bank_transaction_id), decision === "approve" ? "matched" : "review_required"]
    );
    await tx.unsafe(
      "INSERT INTO treasury.reconciliation_match_review_events " +
      "(organization_id,reconciliation_match_id,actor_id,decision,note) VALUES ($1::uuid,$2::uuid,$3::uuid,$4,$5)",
      [organizationId, matchId, String(context.user_id), decision, note]
    );
    await writeAudit(tx, organizationId, String(context.user_id),
      decision === "approve" ? "treasury.reconciliation_match.approved" : "treasury.reconciliation_match.rejected",
      "reconciliation_match", matchId, traceId, { status, note });
    await writeOutbox(tx, organizationId, "reconciliation_match", matchId,
      "treasury.reconciliation_match." + decision, { matchId, status });
    return { id: matchId, bankTransactionId: String(match.bank_transaction_id), journalLineId: String(match.journal_line_id), status };
  });
  return responseJson({
    match: result,
    message: decision === "approve"
      ? "Reconciliation match approved. The general ledger was not changed."
      : "Reconciliation match rejected. The general ledger was not changed."
  });
}
