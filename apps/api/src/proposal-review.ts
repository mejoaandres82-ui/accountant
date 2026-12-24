// Review lifecycle for an accounting proposal. This does not post journal entries.
export type ReviewDecision = "approve" | "reject" | "request_correction";
export type ReviewState = "pending" | "approved" | "rejected" | "correction_requested";
export interface ReviewEvent {
  proposalId: string;
  revision: number;
  actorId: string;
  decision: ReviewDecision;
  note: string | null;
}
export interface ProposalReview {
  proposalId: string;
  revision: number;
  state: ReviewState;
  events: ReviewEvent[];
}
export function newReview(proposalId: string): ProposalReview {
  if (typeof proposalId !== "string" || !proposalId.trim()) throw new Error("Invalid proposal ID");
  return { proposalId, revision: 1, state: "pending", events: [] };
}
export function decideReview(current: ProposalReview, expectedRevision: number, actorId: string,
  decision: ReviewDecision, note: string | null = null): ProposalReview {
  if (current.state !== "pending" || current.revision !== expectedRevision) throw new Error("Review conflict");
  if (typeof actorId !== "string" || !actorId.trim()) throw new Error("Reviewer required");
  if (!["approve", "reject", "request_correction"].includes(decision)) throw new Error("Invalid decision");
  if (note !== null && typeof note !== "string") throw new Error("Invalid note");
  const clean = note?.trim() || null;
  if ((clean?.length ?? 0) > 1000 || (decision !== "approve" && (clean?.length ?? 0) < 5))
    throw new Error("A reason of 5–1000 characters is required for rejection or correction");
  const state: ReviewState = decision === "approve" ? "approved" : decision === "reject" ? "rejected" : "correction_requested";
  return { ...current, state, events: [...current.events, { proposalId: current.proposalId,
    revision: current.revision, actorId, decision, note: clean }] };
}
export function resubmitReview(current: ProposalReview, expectedRevision: number): ProposalReview {
  if (current.state !== "correction_requested" || current.revision !== expectedRevision) throw new Error("Review conflict");
  return { ...current, revision: current.revision + 1, state: "pending", events: [...current.events] };
}
