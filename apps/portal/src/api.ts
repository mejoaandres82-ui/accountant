import { config } from "./config";

export interface Organization {
  id: string;
  name: string;
  slug: string;
  role: string;
  scopes: unknown;
}

export interface LegalEntity {
  id: string;
  legal_name: string;
  rfc: string | null;
  entity_type: string;
  tax_regime_code: string | null;
  status: string;
}

export type DocumentStatus = "quarantined" | "accepted" | "rejected" | "archived";

export interface AccountingDocument {
  id: string;
  legalEntityId: string | null;
  documentType: string;
  sourceType: string;
  mimeType: string;
  byteLength: number;
  sha256: string;
  receivedAt: string;
  documentDate: string | null;
  status: DocumentStatus;
  originalFilename: string | null;
  createdAt: string;
}

export interface DocumentDetail extends AccountingDocument {
  scanStatus: string;
}

interface ApiErrorPayload {
  error?: { code?: string; message?: string; traceId?: string };
}

async function request<T>(path: string, token: string, init: RequestInit = {}): Promise<T> {
  if (!config.apiBaseUrl) throw new Error("La API no está configurada.");
  const headers = new Headers(init.headers);
  headers.set("Authorization", `Bearer ${token}`);
  headers.set("Accept", "application/json");

  const response = await fetch(`${config.apiBaseUrl}${path}`, {
    ...init,
    headers,
    credentials: "omit",
    cache: "no-store"
  });

  if (!response.ok) {
    let payload: ApiErrorPayload = {};
    try { payload = await response.json() as ApiErrorPayload; } catch { /* non-JSON error */ }
    const error = new Error(payload.error?.message ?? `La solicitud falló (HTTP ${response.status}).`);
    Object.assign(error, { code: payload.error?.code, status: response.status, traceId: payload.error?.traceId });
    throw error;
  }
  return response.json() as Promise<T>;
}

export async function getOrganizations(token: string): Promise<Organization[]> {
  const data = await request<{ organizations?: Organization[] }>("/api/v1/me", token);
  return data.organizations ?? [];
}

export async function getLegalEntities(token: string, organizationId: string): Promise<LegalEntity[]> {
  const data = await request<{ legalEntities?: LegalEntity[] }>(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/legal-entities`, token
  );
  return data.legalEntities ?? [];
}

export interface DocumentPage {
  documents: AccountingDocument[];
  pagination: { limit: number; hasMore: boolean; nextCursor: string | null };
}

export interface DocumentFilters {
  status: string;
  documentType: string;
  legalEntityId: string;
  cursor: string | null;
}

export async function getDocuments(token: string, organizationId: string, filters: DocumentFilters): Promise<DocumentPage> {
  const query = new URLSearchParams({ limit: "50" });
  if (filters.status) query.set("status", filters.status);
  if (filters.documentType) query.set("documentType", filters.documentType);
  if (filters.legalEntityId) query.set("legalEntityId", filters.legalEntityId);
  if (filters.cursor) query.set("before", filters.cursor);
  return request<DocumentPage>(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/documents?${query.toString()}`, token
  );
}

export async function getDocument(token: string, organizationId: string, documentId: string): Promise<DocumentDetail> {
  const data = await request<{ document: DocumentDetail }>(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/documents/${encodeURIComponent(documentId)}`, token
  );
  return data.document;
}

export async function uploadDocument(
  token: string,
  organizationId: string,
  file: File,
  legalEntityId: string,
  documentType: string
): Promise<{ documentId: string; status: string; message?: string }> {
  if (file.size < 1 || file.size > 10 * 1024 * 1024) {
    throw new Error("El archivo debe pesar entre 1 byte y 10 MiB.");
  }
  const form = new FormData();
  form.set("file", file, file.name);
  if (legalEntityId) form.set("legalEntityId", legalEntityId);
  form.set("documentType", documentType);

  return request(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/documents`,
    token,
    {
      method: "POST",
      headers: { "Idempotency-Key": crypto.randomUUID() },
      body: form
    }
  );
}
