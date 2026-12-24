import { describe, expect, it } from "vitest";
import { reconcileBankLedger, type ReconciliationRow } from "../src/bank-reconciliation";

const row = (id: string, reference: string, amountMinor: string, currency = "MXN"): ReconciliationRow =>
  ({ id, reference, amountMinor, currency });

describe("bank ledger reconciliation", () => {
  it("matches only a unique reference, currency and signed amount", () => {
    const r = reconcileBankLedger([row("b1", " A ", "-1050")], [row("l1", "A", "-1050")]);
    expect(r.counts.matched).toBe(1);
    expect(r.requiresReview).toBe(false);
  });
  it("flags amount and sign differences", () => {
    const r = reconcileBankLedger([row("b", "A", "-100")], [row("l", "A", "100")]);
    expect(r.counts.amount_mismatch).toBe(1);
    expect(r.requiresReview).toBe(true);
  });
  it("never chooses between duplicate references", () => {
    const r = reconcileBankLedger([row("b1", "A", "100"), row("b2", "A", "100")], [row("l", "A", "100")]);
    expect(r.groups[0]?.status).toBe("ambiguous");
    expect(r.requiresReview).toBe(true);
  });
  it("keeps currencies separate and reports missing sides", () => {
    const r = reconcileBankLedger([row("b", "A", "100", "MXN")], [row("l", "A", "100", "USD")]);
    expect(r.counts.bank_only).toBe(1);
    expect(r.counts.ledger_only).toBe(1);
  });
  it("rejects duplicate IDs and malformed amounts", () => {
    expect(() => reconcileBankLedger([row("b", "A", "100"), row("b", "B", "200")], [])).toThrow();
    expect(() => reconcileBankLedger([row("b", "A", "1.25")], [])).toThrow();
  });
  it("preserves large integer precision", () => {
    const r = reconcileBankLedger([row("b", "A", "9007199254740993")], [row("l", "A", "9007199254740992")]);
    expect(r.counts.amount_mismatch).toBe(1);
  });
  it("handles empty input without inventing matches", () => {
    const r = reconcileBankLedger([], []);
    expect(r.groups).toEqual([]);
    expect(r.counts.matched).toBe(0);
  });
});
