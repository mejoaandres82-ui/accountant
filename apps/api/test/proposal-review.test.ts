import { describe, expect, it } from "vitest";
import { newReview, decideReview, resubmitReview } from "../src/proposal-review";
describe("proposal review lifecycle", () => {
  it("approves once without mutating the original", () => {
    const p = newReview("p1");
    const a = decideReview(p, 1, "reviewer", "approve");
    expect(a.state).toBe("approved");
    expect(a.events).toHaveLength(1);
    expect(p.state).toBe("pending");
    expect(() => decideReview(a, 1, "reviewer", "approve")).toThrow();
  });
  it("requires a reason for correction and rejection", () => {
    const p = newReview("p1");
    expect(() => decideReview(p, 1, "reviewer", "reject")).toThrow();
    expect(() => decideReview(p, 1, "reviewer", "request_correction", "no")).toThrow();
    expect(decideReview(p, 1, "reviewer", "reject", "Documento incorrecto").state).toBe("rejected");
  });
  it("preserves history across correction and rejects stale decisions", () => {
    const p = decideReview(newReview("p1"), 1, "reviewer", "request_correction", "Falta soporte");
    const next = resubmitReview(p, 1);
    expect(next.revision).toBe(2);
    expect(next.events).toHaveLength(1);
    expect(() => decideReview(next, 1, "reviewer", "approve")).toThrow();
    expect(decideReview(next, 2, "reviewer", "approve").events).toHaveLength(2);
  });
  it("requires an actor and prevents resubmission of approved proposals", () => {
    const p = newReview("p1");
    expect(() => decideReview(p, 1, "", "approve")).toThrow();
    expect(() => resubmitReview(decideReview(p, 1, "reviewer", "approve"), 1)).toThrow();
  });
});
