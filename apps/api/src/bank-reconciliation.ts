// Pure, review-only reconciliation. Amounts are signed integer minor units.
// Caller must supply a single legal entity, account and currency per run.
export interface ReconciliationRow {
  id: string;
  reference: string;
  currency: string;
  amountMinor: string;
}
export type ReconciliationStatus = "matched" | "amount_mismatch" | "ambiguous" | "bank_only" | "ledger_only";
export interface ReconciliationGroup {
  reference: string;
  currency: string;
  status: ReconciliationStatus;
  bankIds: string[];
  ledgerIds: string[];
}
export interface ReconciliationResult {
  groups: ReconciliationGroup[];
  counts: Record<ReconciliationStatus, number>;
  requiresReview: boolean;
}

function validate(rows: readonly ReconciliationRow[], side: string): void {
  const ids = new Set<string>();
  for (const row of rows) {
    if (!row || typeof row.id !== "string" || !row.id.trim() || ids.has(row.id) ||
        typeof row.reference !== "string" || !row.reference.trim() ||
        typeof row.currency !== "string" || !/^[A-Z]{3}$/.test(row.currency) ||
        typeof row.amountMinor !== "string" || !/^-?(0|[1-9][0-9]{0,17})$/.test(row.amountMinor)) {
      throw new Error("Invalid or duplicate " + side + " reconciliation row");
    }
    ids.add(row.id);
  }
}

export function reconcileBankLedger(
  bank: readonly ReconciliationRow[], ledger: readonly ReconciliationRow[]
): ReconciliationResult {
  validate(bank, "bank");
  validate(ledger, "ledger");
  type Bucket = { reference: string; currency: string; bank: ReconciliationRow[]; ledger: ReconciliationRow[] };
  const buckets = new Map<string, Bucket>();
  for (const [side, rows] of [["bank", bank], ["ledger", ledger]] as const) {
    for (const row of rows) {
      const reference = row.reference.trim();
      const key = JSON.stringify([reference, row.currency]);
      let bucket = buckets.get(key);
      if (!bucket) {
        bucket = { reference, currency: row.currency, bank: [], ledger: [] };
        buckets.set(key, bucket);
      }
      bucket[side].push(row);
    }
  }
  const counts: Record<ReconciliationStatus, number> = {
    matched: 0, amount_mismatch: 0, ambiguous: 0, bank_only: 0, ledger_only: 0
  };
  const groups: ReconciliationGroup[] = [];
  for (const bucket of buckets.values()) {
    const { bank: b, ledger: l } = bucket;
    let status: ReconciliationStatus;
    if (b.length > 1 || l.length > 1) status = "ambiguous";
    else if (!b.length) status = "ledger_only";
    else if (!l.length) status = "bank_only";
    else status = BigInt(b[0]!.amountMinor) === BigInt(l[0]!.amountMinor) ? "matched" : "amount_mismatch";
    counts[status]++;
    groups.push({ reference: bucket.reference, currency: bucket.currency, status,
      bankIds: b.map(r => r.id), ledgerIds: l.map(r => r.id) });
  }
  return { groups, counts, requiresReview: groups.some(g => g.status !== "matched") };
}
