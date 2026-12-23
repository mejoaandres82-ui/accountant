import { HttpError } from "./errors";

export const NODALTRA_AGRO_EVENT_TYPES = [
  "agro.input_purchase",
  "agro.loss_recorded",
  "agro.marketplace_settlement_issued",
  "agro.marketplace_payment_confirmed"
] as const;

export type NodaltraAgroEventType = typeof NODALTRA_AGRO_EVENT_TYPES[number];

export interface NodaltraAgroEvent {
  sourceTenantId: string;
  externalEventId: string;
  eventType: NodaltraAgroEventType;
  occurredAt: string;
  description: string;
  transaction: {
    date: string;
    currencyCode: "MXN";
    amountMxn: string;
  };
  metadata: Record<string, unknown>;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const EVENT_TYPES = new Set<string>(NODALTRA_AGRO_EVENT_TYPES);
const AMOUNT = /^(?:0|[1-9][0-9]{0,13})(?:\.[0-9]{1,6})?$/;

function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value && typeof value === "object" && !Array.isArray(value));
}

function validDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(value + "T00:00:00.000Z");
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function parseNodaltraAgroEvent(value: unknown): NodaltraAgroEvent {
  if (!isRecord(value)) throw new HttpError(400, "INVALID_AGRO_EVENT", "A JSON event object is required.");
  const sourceTenantId = typeof value.sourceTenantId === "string" ? value.sourceTenantId : "";
  const externalEventId = typeof value.externalEventId === "string" ? value.externalEventId.trim() : "";
  const eventType = typeof value.eventType === "string" ? value.eventType : "";
  const occurredAt = typeof value.occurredAt === "string" ? value.occurredAt : "";
  const description = typeof value.description === "string" ? value.description.trim() : "";
  const transaction = value.transaction;
  const metadata = value.metadata;

  if (!UUID.test(sourceTenantId)) {
    throw new HttpError(400, "INVALID_SOURCE_TENANT", "A valid Agro tenant UUID is required.");
  }
  if (!externalEventId || externalEventId.length > 128 || !/^[A-Za-z0-9:_-]+$/.test(externalEventId)) {
    throw new HttpError(400, "INVALID_EXTERNAL_EVENT_ID", "The external event ID is invalid.");
  }
  if (!EVENT_TYPES.has(eventType)) {
    throw new HttpError(400, "UNSUPPORTED_AGRO_EVENT", "The Agro event type is not supported.");
  }
  const occurred = new Date(occurredAt);
  if (!occurredAt || !Number.isFinite(occurred.getTime()) || !/[Tt]/.test(occurredAt)) {
    throw new HttpError(400, "INVALID_EVENT_TIME", "occurredAt must be an ISO-8601 timestamp.");
  }
  if (!description || description.length > 240) {
    throw new HttpError(400, "INVALID_EVENT_DESCRIPTION", "The event description must contain 1–240 characters.");
  }
  if (!isRecord(transaction)) {
    throw new HttpError(400, "INVALID_EVENT_TRANSACTION", "A financial transaction snapshot is required.");
  }
  const date = transaction.date;
  const currencyCode = transaction.currencyCode;
  const amountRaw = transaction.amountMxn;
  const amountMxn = typeof amountRaw === "number" && Number.isFinite(amountRaw)
    ? String(amountRaw)
    : typeof amountRaw === "string" ? amountRaw.trim() : "";
  if (!validDate(date)) {
    throw new HttpError(400, "INVALID_TRANSACTION_DATE", "A valid YYYY-MM-DD transaction date is required.");
  }
  if (currencyCode !== "MXN") {
    throw new HttpError(400, "UNSUPPORTED_CURRENCY", "The initial Agro integration accepts MXN only.");
  }
  if (!AMOUNT.test(amountMxn) || Number(amountMxn) <= 0 || Number(amountMxn) > 99999999999999.999999) {
    throw new HttpError(400, "INVALID_TRANSACTION_AMOUNT", "The transaction amount must be positive and contain at most six decimal places.");
  }
  if (!isRecord(metadata)) {
    throw new HttpError(400, "INVALID_EVENT_METADATA", "Event metadata must be a JSON object.");
  }
  if (JSON.stringify(metadata).length > 12_000) {
    throw new HttpError(413, "EVENT_METADATA_TOO_LARGE", "Event metadata exceeds the 12 KB limit.");
  }

  return {
    sourceTenantId,
    externalEventId,
    eventType: eventType as NodaltraAgroEventType,
    occurredAt: occurred.toISOString(),
    description,
    transaction: { date, currencyCode: "MXN", amountMxn },
    metadata
  };
}

export async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}
