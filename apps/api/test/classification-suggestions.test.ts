import { describe, expect, it } from "vitest";
import { suggestClassification, type ClassificationRule } from "../src/classification-suggestions";

const rule: ClassificationRule = { id: "r1", version: 1, priority: 10, enabled: true,
  match: { field: "description", contains: "combustible" }, accountCode: "601" };
const entry = { id: "e1", description: "Compra COMBUSTIBLE", counterparty: "Proveedor" };
describe("classification suggestions", () => {
  it("suggests an account without posting", () => {
    expect(suggestClassification([entry], [rule])[0]).toEqual({
      id: "e1", status: "suggested", accountCode: "601", ruleIds: ["r1"], requiresReview: true
    });
  });
  it("leaves unmatched and disabled rules for review", () => {
    expect(suggestClassification([entry], [{ ...rule, enabled: false }])[0]?.status).toBe("unmatched");
  });
  it("flags conflicting rules at the same priority", () => {
    const result = suggestClassification([entry], [rule, { ...rule, id: "r2", accountCode: "602" }])[0];
    expect(result?.status).toBe("ambiguous");
    expect(result?.accountCode).toBeNull();
  });
  it("uses the highest priority", () => {
    expect(suggestClassification([entry], [rule, { ...rule, id: "r2", priority: 20, accountCode: "602" }])[0]?.accountCode).toBe("602");
  });
  it("rejects duplicate entries and invalid rules", () => {
    expect(() => suggestClassification([entry, entry], [rule])).toThrow();
    expect(() => suggestClassification([entry], [rule, rule])).toThrow();
    expect(() => suggestClassification([entry], [{ ...rule, match: { field: "description", contains: " " } }])).toThrow();
  });
});
