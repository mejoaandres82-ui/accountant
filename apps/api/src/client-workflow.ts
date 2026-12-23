import { HttpError } from "./errors";

export interface ClientInvitationInput {
  email: string;
  legalEntityId: string;
}

export interface ClientTaskDecisionInput {
  decision: "accept" | "request_correction";
  note: string | null;
}

export const CLIENT_ONBOARDING_TASKS = [
  {
    taskKey: "tax_status_certificate",
    title: "Constancia de Situación Fiscal",
    description: "Comparte una liga privada al PDF vigente de la constancia de la entidad.",
    documentType: "other"
  },
  {
    taskKey: "proof_of_address",
    title: "Comprobante de domicilio fiscal",
    description: "Comparte un comprobante reciente de domicilio fiscal.",
    documentType: "other"
  },
  {
    taskKey: "incorporation_documents",
    title: "Acta constitutiva y poderes vigentes",
    description: "Cuando aplique, comparte el acta y los poderes necesarios para identificar representantes.",
    documentType: "contract"
  },
  {
    taskKey: "bank_statement",
    title: "Estado de cuenta bancario",
    description: "Comparte el estado de cuenta del periodo solicitado mediante una liga privada.",
    documentType: "bank_statement"
  },
  {
    taskKey: "sales_invoices",
    title: "CFDI emitidos",
    description: "Comparte el repositorio privado de CFDI emitidos del periodo de incorporación.",
    documentType: "invoice"
  },
  {
    taskKey: "purchase_invoices",
    title: "CFDI recibidos",
    description: "Comparte el repositorio privado de CFDI recibidos del periodo de incorporación.",
    documentType: "invoice"
  },
  {
    taskKey: "payroll_support",
    title: "Soporte de nómina",
    description: "Si la entidad tiene personal, comparte el soporte de nómina aplicable.",
    documentType: "payroll_support"
  }
] as const;

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

export function parseClientInvitation(value: unknown): ClientInvitationInput {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_CLIENT_INVITATION", "Invitation details are required.");
  }
  const body = value as Record<string, unknown>;
  const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const legalEntityId = typeof body.legalEntityId === "string" ? body.legalEntityId.trim() : "";
  if (!email || email.length > 254 || !EMAIL_PATTERN.test(email)) {
    throw new HttpError(400, "INVALID_INVITATION_EMAIL", "Enter a valid client email address.");
  }
  if (!UUID_PATTERN.test(legalEntityId)) {
    throw new HttpError(400, "INVALID_LEGAL_ENTITY_ID", "A valid legal entity UUID is required.");
  }
  return { email, legalEntityId };
}

export function parseClientTaskDecision(value: unknown): ClientTaskDecisionInput {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpError(400, "INVALID_TASK_DECISION", "A task review decision is required.");
  }
  const body = value as Record<string, unknown>;
  if (body.decision !== "accept" && body.decision !== "request_correction") {
    throw new HttpError(400, "INVALID_TASK_DECISION", "Decision must be accept or request_correction.");
  }
  const note = typeof body.note === "string" ? body.note.trim() : "";
  if (body.decision === "request_correction" && (note.length < 5 || note.length > 1000)) {
    throw new HttpError(400, "TASK_CORRECTION_NOTE_REQUIRED", "Explain the requested correction in 5–1000 characters.");
  }
  if (body.decision === "accept" && note.length > 1000) {
    throw new HttpError(400, "INVALID_TASK_NOTE", "The review note cannot exceed 1000 characters.");
  }
  return { decision: body.decision, note: note || null };
}

export function createClientInvitationToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
}

export async function hashClientInvitationToken(token: string): Promise<string> {
  if (!/^[0-9a-f]{64}$/i.test(token)) {
    throw new HttpError(400, "INVALID_INVITATION_TOKEN", "The invitation link is invalid.");
  }
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token.toLowerCase()));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}
