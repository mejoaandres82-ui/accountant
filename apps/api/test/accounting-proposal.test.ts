import { describe, expect, it } from "vitest";
import { assembleProposal, reviewProposal } from "../src/accounting-proposal";
import { decideReview } from "../src/proposal-review";
const base = {
  id: "p1", legalEntityId: "entity1", period: "2026-12",
  entries: [{ id: "e1", description: "Compra", counterparty: "Proveedor" }],
  rules: [{ id: "r1", version: 1, priority: 1, enabled: true,
    match: { field: "description" as const, contains: "compra" }, accountCode: "601" }],
  bank: [{ id: "b1", reference: "R1", currency: "MXN", amountMinor: "100" }],
  ledger: [{ id: "l1", reference: "R1", currency: "MXN", amountMinor: "100" }]
};
describe("accounting proposal assembly", () => {
  it("combines classification and reconciliation without posting", () => {
    const p = assembleProposal(base);
    expect(p.blockingIssues).toEqual([]);
    expect(p.review.state).toBe("pending");
    expect(p.postingAllowed).toBe(false);
    expect(decideReview(p.review, 1, "accountant", "approve").state).toBe("approved");
  });
  it("flags missing rules and unmatched bank entries", () => {
    const p = assembleProposal({ ...base, rules: [], ledger: [] });
    expect(p.blockingIssues).toContain("CLASSIFICATION_REVIEW");
    expect(p.blockingIssues).toContain("RECONCILIATION_REVIEW");
  });
  it("flags empty inputs and rejects invalid periods", () => {
    expect(assembleProposal({ ...base, entries: [], bank: [], ledger: [] }).blockingIssues)
      .toEqual(["NO_CLASSIFICATIONS", "NO_RECONCILIATION"]);
    expect(() => assembleProposal({ ...base, period: "2026-13" })).toThrow();
  });
});

it("prevents approval while blockers remain", () => {
  const p = assembleProposal({ ...base, rules: [] });
  expect(() => reviewProposal(p, 1, "accountant", "approve")).toThrow();
  expect(reviewProposal(p, 1, "accountant", "request_correction", "Falta clasificar").review.state).toBe("correction_requested");
});
