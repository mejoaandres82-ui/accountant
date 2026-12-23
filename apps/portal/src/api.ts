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

export type DocumentStatus =
  | "quarantined"
  | "pending_review"
  | "needs_access"
  | "accepted"
  | "rejected"
  | "archived";

export interface AccountingDocument {
  id: string;
  legalEntityId: string | null;
  documentType: string;
  sourceType: string;
  sourceProvider: string | null;
  storageMode: "customer_managed" | "platform_storage";
  mimeType: string;
  byteLength: number;
  sha256: string | null;
  receivedAt: string;
  documentDate: string | null;
  status: DocumentStatus;
  originalFilename: string | null;
  createdAt: string;
}

export interface DocumentDetail extends AccountingDocument {
  scanStatus: string;
  sourceUrl: string | null;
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

export interface NewDocumentReference {
  sourceUrl: string;
  displayName: string;
  legalEntityId: string;
  documentType: string;
  taskId?: string;
}

export async function registerDocumentReference(
  token: string,
  organizationId: string,
  reference: NewDocumentReference
): Promise<{
  documentId: string;
  status: string;
  sourceType: string;
  storageMode: string;
  sourceProvider: string;
  idempotentReplay: boolean;
  message: string;
}> {
  return request(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/document-references`,
    token,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Idempotency-Key": crypto.randomUUID()
      },
      body: JSON.stringify(reference)
    }
  );
}

export interface ClientTask {
  id: string;
  legal_entity_id: string;
  task_key: string;
  title: string;
  description: string;
  document_type: string;
  status: "requested" | "submitted" | "accepted" | "needs_correction" | "waived";
  document_reference_id: string | null;
  due_at: string | null;
  submitted_at: string | null;
  reviewed_at: string | null;
  response_note: string | null;
  client_email?: string;
  created_at: string;
}

export async function createClientInvitation(
  token: string,
  organizationId: string,
  invitation: { email: string; legalEntityId: string }
): Promise<{
  invitationId: string;
  invitationToken: string;
  email: string;
  expiresAt: string;
  checklistCount: number;
  delivery: string;
  message: string;
}> {
  return request(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/client-invitations`,
    token,
    { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(invitation) }
  );
}

export async function acceptClientInvitation(token: string, invitationToken: string): Promise<{
  accepted: boolean;
  organizationId: string;
  legalEntityId: string;
  organizationName: string;
  message: string;
}> {
  return request("/api/v1/client-invitations/accept", token, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ token: invitationToken })
  });
}

export async function getClientTasks(token: string, organizationId: string): Promise<ClientTask[]> {
  const data = await request<{ tasks?: ClientTask[] }>(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/client-tasks`, token
  );
  return data.tasks ?? [];
}

export async function reviewClientTask(
  token: string,
  organizationId: string,
  taskId: string,
  decision: "accept" | "request_correction",
  note?: string
): Promise<void> {
  await request(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/client-tasks/${encodeURIComponent(taskId)}`,
    token,
    {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ decision, note })
    }
  );
}


export interface InAppNotification {
  id: string;
  notification_type: string;
  title: string;
  body: string;
  priority: "low" | "normal" | "high" | "urgent";
  resource_type: string;
  resource_id: string;
  created_at: string;
  read_at: string | null;
  metadata: Record<string, unknown>;
}

export interface InAppNotificationInbox {
  notifications: InAppNotification[];
  unreadCount: number;
}

export async function getInAppNotifications(
  token: string,
  organizationId: string,
  unreadOnly = false
): Promise<InAppNotificationInbox> {
  return request(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/notifications?limit=50${unreadOnly ? "&unreadOnly=true" : ""}`,
    token
  );
}

export async function markInAppNotificationRead(
  token: string,
  organizationId: string,
  notificationId: string
): Promise<void> {
  await request(
    `/api/v1/orgs/${encodeURIComponent(organizationId)}/notifications/${encodeURIComponent(notificationId)}/read`,
    token,
    { method: "PATCH" }
  );
}
