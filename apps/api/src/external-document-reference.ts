import { HttpError } from "./errors";

export type ExternalDocumentProvider =
  | "google_drive"
  | "microsoft_onedrive"
  | "microsoft_sharepoint"
  | "dropbox"
  | "box";

export interface ExternalDocumentReferenceInput {
  legalEntityId: string | null;
  documentType: "unclassified" | "invoice" | "receipt" | "bank_statement" | "payroll_support" | "contract" | "other";
  sourceProvider: ExternalDocumentProvider;
  sourceUrl: string;
  displayName: string;
  taskId: string | null;
}

const DOCUMENT_TYPES = new Set([
  "unclassified", "invoice", "receipt", "bank_statement",
  "payroll_support", "contract", "other"
]);

export function parseExternalDocumentReference(value: unknown): ExternalDocumentReferenceInput {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_DOCUMENT_REFERENCE", "A JSON document reference is required.");
  }

  const body = value as Record<string, unknown>;
  const rawUrl = typeof body.sourceUrl === "string" ? body.sourceUrl.trim() : "";
  if (!rawUrl || rawUrl.length > 2048) {
    throw new HttpError(400, "INVALID_DOCUMENT_URL", "The source URL must contain 1–2048 characters.");
  }

  let url: URL;
  try {
    url = new URL(rawUrl);
  } catch {
    throw new HttpError(400, "INVALID_DOCUMENT_URL", "The source URL is invalid.");
  }

  if (
    url.protocol !== "https:" ||
    url.username ||
    url.password ||
    url.port ||
    url.hash ||
    url.hostname.length > 253
  ) {
    throw new HttpError(400, "UNSAFE_DOCUMENT_URL", "Only HTTPS links without credentials, custom ports or fragments are allowed.");
  }

  if (url.toString().length > 2048) {
    throw new HttpError(400, "INVALID_DOCUMENT_URL", "The normalized source URL exceeds 2048 characters.");
  }

  const host = url.hostname.toLowerCase();
  let sourceProvider: ExternalDocumentProvider | null = null;
  if (host === "drive.google.com" || host === "docs.google.com") sourceProvider = "google_drive";
  else if (host === "onedrive.live.com" || host === "1drv.ms") sourceProvider = "microsoft_onedrive";
  else if (host.endsWith(".sharepoint.com")) sourceProvider = "microsoft_sharepoint";
  else if (host === "dropbox.com" || host === "www.dropbox.com") sourceProvider = "dropbox";
  else if (host === "app.box.com") sourceProvider = "box";

  if (!sourceProvider) {
    throw new HttpError(
      400,
      "DOCUMENT_PROVIDER_NOT_SUPPORTED",
      "Use a private Google Drive, OneDrive, SharePoint, Dropbox or Box link."
    );
  }

  const legalEntityId =
    typeof body.legalEntityId === "string" && body.legalEntityId.trim()
      ? body.legalEntityId.trim()
      : null;
  if (legalEntityId && !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(legalEntityId)) {
    throw new HttpError(400, "INVALID_LEGAL_ENTITY_ID", "The legal entity ID must be a UUID.");
  }

  const documentType =
    typeof body.documentType === "string" && DOCUMENT_TYPES.has(body.documentType)
      ? body.documentType
      : "unclassified";
  const displayName =
    typeof body.displayName === "string" ? body.displayName.trim() : "";
  const taskId = typeof body.taskId === "string" && body.taskId.trim() ? body.taskId.trim() : null;
  if (taskId && !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(taskId)) {
    throw new HttpError(400, "INVALID_CLIENT_TASK_ID", "The client task ID must be a UUID.");
  }
  if (!displayName || displayName.length > 180) {
    throw new HttpError(400, "INVALID_DOCUMENT_NAME", "The document name must contain 1–180 characters.");
  }

  return {
    legalEntityId,
    documentType: documentType as ExternalDocumentReferenceInput["documentType"],
    sourceProvider,
    sourceUrl: url.toString(),
    displayName,
    taskId
  };
}
