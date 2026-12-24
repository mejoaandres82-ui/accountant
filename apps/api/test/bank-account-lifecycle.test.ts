import { describe, expect, it } from "vitest";
import {
  normalizeMaskedBankReference,
  parseBankAccountRegistration,
  parseBankAccountVerification
} from "../src/bank-account-lifecycle";

const registration = {
  legalEntityId: "123e4567-e89b-42d3-a456-426614174000",
  bankName: "Banco Demo",
  accountReferenceMasked: "****-1234",
  currencyCode: "mxn",
  effectiveFrom: "2026-12-01"
};

describe("bank account registration", () => {
  it("normalizes masked account references to last four digits only", () => {
    expect(normalizeMaskedBankReference("•••• 6789")).toBe("•••• 6789");
    expect(normalizeMaskedBankReference("****-1234")).toBe("•••• 1234");
    expect(() => normalizeMaskedBankReference("12345678901234")).toThrow();
    expect(() => normalizeMaskedBankReference("****123")).toThrow();
  });

  it("accepts a bank account registration with a masked reference and supported currency", () => {
    expect(parseBankAccountRegistration(registration, "2026-12-23")).toEqual({
      ...registration,
      accountReferenceMasked: "•••• 1234",
      currencyCode: "MXN"
    });
  });

  it("defaults effective date and rejects invalid dates, currencies and names", () => {
    expect(parseBankAccountRegistration({ ...registration, effectiveFrom: undefined }, "2026-12-23").effectiveFrom)
      .toBe("2026-12-23");
    expect(() => parseBankAccountRegistration({ ...registration, effectiveFrom: "2026-02-30" })).toThrow();
    expect(() => parseBankAccountRegistration({ ...registration, currencyCode: "XYZ" })).toThrow();
    expect(() => parseBankAccountRegistration({ ...registration, bankName: " " })).toThrow();
    expect(() => parseBankAccountRegistration({ ...registration, legalEntityId: "not-a-uuid" })).toThrow();
  });
});

describe("bank account verification", () => {
  it("requires a human verification method and a substantive review note", () => {
    expect(parseBankAccountVerification({
      verificationMethod: "bank_statement_review",
      reviewNote: "The legal name and account suffix match the statement."
    })).toEqual({
      verificationMethod: "bank_statement_review",
      reviewNote: "The legal name and account suffix match the statement.",
      sourceReferenceId: null
    });
    expect(() => parseBankAccountVerification({ verificationMethod: "automatic", reviewNote: "Looks okay to me." })).toThrow();
    expect(() => parseBankAccountVerification({ verificationMethod: "bank_portal_confirmation", reviewNote: "No" })).toThrow();
  });

  it("accepts an optional evidence reference only when it is a UUID", () => {
    expect(parseBankAccountVerification({
      verificationMethod: "in_person_confirmation",
      reviewNote: "Confirmed with an authorized representative.",
      sourceReferenceId: "123e4567-e89b-42d3-a456-426614174000"
    }).sourceReferenceId).toBe("123e4567-e89b-42d3-a456-426614174000");
    expect(() => parseBankAccountVerification({
      verificationMethod: "in_person_confirmation",
      reviewNote: "Confirmed with an authorized representative.",
      sourceReferenceId: "not-a-uuid"
    })).toThrow();
  });
});
