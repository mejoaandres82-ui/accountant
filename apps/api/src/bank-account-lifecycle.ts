import { HttpError } from "./errors";

const SUPPORTED_CURRENCIES = new Set([
  "MXN","USD","CAD","EUR","GBP","AUD","NZD","CHF",
  "JPY","KRW","CLP","VND","KWD","BHD","JOD","OMR","TND"
]);
const VERIFICATION_METHODS = new Set([
  "bank_statement_review",
  "bank_portal_confirmation",
  "in_person_confirmation"
]);

export interface BankAccountRegistrationInput {
  legalEntityId: string;
  bankName: string;
  accountReferenceMasked: string;
  currencyCode: string;
  effectiveFrom: string;
}

export interface BankAccountVerificationInput {
  verificationMethod: "bank_statement_review" | "bank_portal_confirmation" | "in_person_confirmation";
  reviewNote: string;
  sourceReferenceId: string | null;
}

function validCalendarDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const [year, month, day] = value.split("-").map(Number);
  const date = new Date(Date.UTC(year!, month! - 1, day!));
  return date.getUTCFullYear() === year && date.getUTCMonth() === month! - 1 && date.getUTCDate() === day;
}

export function normalizeMaskedBankReference(value: unknown): string {
  if (typeof value !== "string") {
    throw new HttpError(400, "BANK_REFERENCE_MASK_REQUIRED", "Only a masked bank account reference is accepted.");
  }
  const compact = value.trim().replace(/[\s-]/g, "");
  if (!/^[*•xX]{2,}\d{4}$/.test(compact)) {
    throw new HttpError(400, "BANK_REFERENCE_MASK_INVALID", "Enter a masked account reference ending in its last four digits, for example •••• 1234.");
  }
  return "•••• " + compact.slice(-4);
}

export function parseBankAccountRegistration(
  value: Record<string, unknown>,
  today = new Date().toISOString().slice(0, 10)
): BankAccountRegistrationInput {
  if (typeof value.legalEntityId !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value.legalEntityId)) {
    throw new HttpError(400, "LEGAL_ENTITY_REQUIRED", "A valid legal entity is required.");
  }
  const bankName = typeof value.bankName === "string" ? value.bankName.trim() : "";
  if (bankName.length < 2 || bankName.length > 120) {
    throw new HttpError(400, "BANK_NAME_INVALID", "The bank name must contain 2–120 characters.");
  }
  const accountReferenceMasked = normalizeMaskedBankReference(value.accountReferenceMasked);
  const currencyCode = typeof value.currencyCode === "string" ? value.currencyCode.trim().toUpperCase() : "";
  if (!SUPPORTED_CURRENCIES.has(currencyCode)) {
    throw new HttpError(400, "BANK_CURRENCY_UNSUPPORTED", "Choose a supported ISO currency code.");
  }
  const effectiveFrom = typeof value.effectiveFrom === "string" && value.effectiveFrom.trim()
    ? value.effectiveFrom.trim()
    : today;
  if (!validCalendarDate(effectiveFrom)) {
    throw new HttpError(400, "BANK_ACCOUNT_EFFECTIVE_DATE_INVALID", "Use a valid date in YYYY-MM-DD format.");
  }
  return {
    legalEntityId: value.legalEntityId,
    bankName,
    accountReferenceMasked,
    currencyCode,
    effectiveFrom
  };
}

export function parseBankAccountVerification(
  value: Record<string, unknown>
): BankAccountVerificationInput {
  const verificationMethod = typeof value.verificationMethod === "string"
    ? value.verificationMethod.trim()
    : "";
  if (!VERIFICATION_METHODS.has(verificationMethod)) {
    throw new HttpError(400, "BANK_VERIFICATION_METHOD_INVALID", "Choose a supported human verification method.");
  }
  const reviewNote = typeof value.reviewNote === "string" ? value.reviewNote.trim() : "";
  if (reviewNote.length < 10 || reviewNote.length > 1000) {
    throw new HttpError(400, "BANK_VERIFICATION_NOTE_REQUIRED", "Record a verification note of 10–1,000 characters.");
  }
  const sourceReferenceId = value.sourceReferenceId === undefined || value.sourceReferenceId === null || value.sourceReferenceId === ""
    ? null
    : typeof value.sourceReferenceId === "string"
      ? value.sourceReferenceId.trim()
      : null;
  if (value.sourceReferenceId !== undefined && value.sourceReferenceId !== null &&
      value.sourceReferenceId !== "" &&
      (!sourceReferenceId || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(sourceReferenceId))) {
    throw new HttpError(400, "BANK_VERIFICATION_REFERENCE_INVALID", "The evidence reference must be a valid UUID.");
  }
  return {
    verificationMethod: verificationMethod as BankAccountVerificationInput["verificationMethod"],
    reviewNote,
    sourceReferenceId
  };
}
