import { suggestClassification, type ClassificationInput, type ClassificationRule } from "./classification-suggestions";
import { reconcileBankLedger, type ReconciliationRow } from "./bank-reconciliation";
import { newReview, decideReview, type ReviewDecision, type ProposalReview } from "./proposal-review";

// In-memory proposal assembly. Persistence and posting are intentionally separate.
export interface AccountingProposal {
  id: string;
  legalEntityId: string;
  period: string;
  classifications: ReturnType<typeof suggestClassification>;
  reconciliation: ReturnType<typeof reconcileBankLedger>;
  review: ProposalReview;
  blockingIssues: string[];
  postingAllowed: false;
}
export function assembleProposal(input: {
  id: string; legalEntityId: string; period: string;
  entries: ClassificationInput[]; rules: ClassificationRule[];
  bank: ReconciliationRow[]; ledger: ReconciliationRow[];
}): AccountingProposal {
  if (!input.legalEntityId.trim() || !/^\d{4}-(0[1-9]|1[0-2])$/.test(input.period))
    throw new Error("Entity and accounting period required");
  const classifications = suggestClassification(input.entries, input.rules);
  const reconciliation = reconcileBankLedger(input.bank, input.ledger);
  const blockingIssues: string[] = [];
  if (!classifications.length) blockingIssues.push("NO_CLASSIFICATIONS");
  if (!reconciliation.groups.length) blockingIssues.push("NO_RECONCILIATION");
  if (classifications.some(c => c.status !== "suggested")) blockingIssues.push("CLASSIFICATION_REVIEW");
  if (reconciliation.requiresReview) blockingIssues.push("RECONCILIATION_REVIEW");
  return { id: input.id, legalEntityId: input.legalEntityId, period: input.period,
    classifications, reconciliation, review: newReview(input.id), blockingIssues, postingAllowed: false };
}

/** A blocked proposal cannot be approved. Approval still never posts to the ledger. */
export function reviewProposal(proposal: AccountingProposal, expectedRevision: number, actorId: string,
  decision: ReviewDecision, note: string | null = null): AccountingProposal {
  if (decision === "approve" && proposal.blockingIssues.length) throw new Error("Proposal has blocking issues");
  return { ...proposal, review: decideReview(proposal.review, expectedRevision, actorId, decision, note) };
}
