// Deterministic suggestions only. Rules must be approved by the accountant before use.
// No tax determination or journal posting is performed.
export interface ClassificationRule {
  id: string;
  version: number;
  priority: number;
  enabled: boolean;
  match: { field: "description" | "counterparty"; contains: string };
  accountCode: string;
}
export interface ClassificationInput {
  id: string;
  description: string;
  counterparty: string;
}
export interface ClassificationSuggestion {
  id: string;
  status: "suggested" | "unmatched" | "ambiguous";
  accountCode: string | null;
  ruleIds: string[];
  requiresReview: true;
}
const normalize = (s: string) => s.trim().toLocaleLowerCase("es-MX");
export function suggestClassification(
  entries: readonly ClassificationInput[], rules: readonly ClassificationRule[]
): ClassificationSuggestion[] {
  const ids = new Set<string>();
  const ruleIds = new Set<string>();
  for (const r of rules) {
    if (!r || typeof r.id !== "string" || !r.id.trim() || ruleIds.has(r.id) ||
      !Number.isSafeInteger(r.version) || r.version < 1 ||
      !Number.isSafeInteger(r.priority) || typeof r.enabled !== "boolean" ||
      !r.match || !["description", "counterparty"].includes(r.match.field) ||
      typeof r.match.contains !== "string" || !r.match.contains.trim() ||
      typeof r.accountCode !== "string" || !r.accountCode.trim()) throw new Error("Invalid classification rule");
    ruleIds.add(r.id);
  }
  return entries.map(e => {
    if (!e || typeof e.id !== "string" || !e.id.trim() || ids.has(e.id) ||
      typeof e.description !== "string" || typeof e.counterparty !== "string") throw new Error("Invalid classification entry");
    ids.add(e.id);
    const matches = rules.filter(r => r.enabled &&
      normalize(e[r.match.field]).includes(normalize(r.match.contains)));
    const best = matches.length ? Math.max(...matches.map(r => r.priority)) : null;
    const winners = matches.filter(r => r.priority === best).sort((a,b) => a.id.localeCompare(b.id));
    const accounts = new Set(winners.map(r => r.accountCode.trim()));
    const status = !winners.length ? "unmatched" : accounts.size === 1 ? "suggested" : "ambiguous";
    return { id: e.id, status, accountCode: status === "suggested" ? [...accounts][0]! : null,
      ruleIds: winners.map(r => r.id), requiresReview: true };
  });
}
