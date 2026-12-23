import { HttpError } from "./errors";

export const DOCUMENT_STATUSES = ["quarantined", "pending_review", "needs_access", "accepted", "rejected", "archived"] as const;
export const DOCUMENT_TYPES = ["unclassified", "invoice", "receipt", "bank_statement", "payroll_support", "contract", "other"] as const;

export type DocumentStatus = typeof DOCUMENT_STATUSES[number];
export type DocumentType = typeof DOCUMENT_TYPES[number];

export interface DocumentListQuery {
  limit: number;
  status: DocumentStatus | null;
  documentType: DocumentType | null;
  legalEntityId: string | null;
  beforeCreatedAt: string | null;
  beforeId: string | null;
}

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function parseEnum<T extends readonly string[]>(value: string | null, allowed: T, parameter: string): T[number] | null {
  if (value === null || value === "") return null;
  if (!(allowed as readonly string[]).includes(value)) {
    throw new HttpError(400, "INVALID_QUERY_PARAMETER", `The ${parameter} query parameter is invalid.`);
  }
  return value as T[number];
}

export function parseDocumentListQuery(url: URL): DocumentListQuery {
  const rawLimit = url.searchParams.get("limit");
  const limit = rawLimit === null ? 25 : Number(rawLimit);
  if (!Number.isSafeInteger(limit) || limit < 1 || limit > 100) {
    throw new HttpError(400, "INVALID_QUERY_PARAMETER", "The limit query parameter must be an integer from 1 to 100.");
  }

  const rawLegalEntityId = url.searchParams.get("legalEntityId");
  const legalEntityId = rawLegalEntityId ? rawLegalEntityId : null;
  if (legalEntityId && !UUID_PATTERN.test(legalEntityId)) {
    throw new HttpError(400, "INVALID_QUERY_PARAMETER", "The legalEntityId query parameter must be a UUID.");
  }

  const rawBefore = url.searchParams.get("before");
  let beforeCreatedAt: string | null = null;
  let beforeId: string | null = null;
  if (rawBefore !== null) {
    const separator = rawBefore.lastIndexOf("|");
    if (separator < 1 || separator === rawBefore.length - 1) {
      throw new HttpError(400, "INVALID_CURSOR", "The pagination cursor is invalid.");
    }
    const datePart = rawBefore.slice(0, separator);
    const idPart = rawBefore.slice(separator + 1);
    const timestamp = Date.parse(datePart);
    if (!Number.isFinite(timestamp) || !UUID_PATTERN.test(idPart)) {
      throw new HttpError(400, "INVALID_CURSOR", "The pagination cursor is invalid.");
    }
    beforeCreatedAt = new Date(timestamp).toISOString();
    beforeId = idPart;
  }

  return {
    limit,
    status: parseEnum(url.searchParams.get("status"), DOCUMENT_STATUSES, "status"),
    documentType: parseEnum(url.searchParams.get("documentType"), DOCUMENT_TYPES, "documentType"),
    legalEntityId,
    beforeCreatedAt,
    beforeId
  };
}
