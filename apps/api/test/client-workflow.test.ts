import { describe, expect, it } from "vitest";
import {
  CLIENT_ONBOARDING_TASKS,
  createClientInvitationToken,
  hashClientInvitationToken,
  parseClientInvitation,
  parseClientTaskDecision
} from "../src/client-workflow";

const entityId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";

describe("one-link client onboarding", () => {
  it("normalizes valid invitation emails and validates the entity", () => {
    expect(parseClientInvitation({ email: "  CLIENT@Example.com ", legalEntityId: entityId }))
      .toEqual({ email: "client@example.com", legalEntityId: entityId });
  });

  it("rejects invalid email addresses and entity identifiers", () => {
    expect(() => parseClientInvitation({ email: "not-an-email", legalEntityId: entityId }))
      .toThrowError(expect.objectContaining({ code: "INVALID_INVITATION_EMAIL" }));
    expect(() => parseClientInvitation({ email: "client@example.com", legalEntityId: "invalid" }))
      .toThrowError(expect.objectContaining({ code: "INVALID_LEGAL_ENTITY_ID" }));
  });

  it("creates a cryptographically random, fixed-length token and stores only its hash", async () => {
    const first = createClientInvitationToken();
    const second = createClientInvitationToken();
    expect(first).toMatch(/^[0-9a-f]{64}$/);
    expect(second).toMatch(/^[0-9a-f]{64}$/);
    expect(second).not.toBe(first);
    const digest = await hashClientInvitationToken(first);
    expect(digest).toMatch(/^[0-9a-f]{64}$/);
    expect(digest).not.toBe(first);
    expect(await hashClientInvitationToken(first)).toBe(digest);
    await expect(hashClientInvitationToken("short"))
      .rejects.toThrowError(expect.objectContaining({ code: "INVALID_INVITATION_TOKEN" }));
  });

  it("ships a stable onboarding checklist with document types", () => {
    expect(CLIENT_ONBOARDING_TASKS).toHaveLength(7);
    expect(new Set(CLIENT_ONBOARDING_TASKS.map((task) => task.taskKey)).size).toBe(7);
    expect(CLIENT_ONBOARDING_TASKS.every((task) => task.title && task.description && task.documentType)).toBe(true);
  });

  it("requires a useful correction explanation and supports acceptance", () => {
    expect(parseClientTaskDecision({ decision: "accept" })).toEqual({ decision: "accept", note: null });
    expect(parseClientTaskDecision({ decision: "request_correction", note: "El enlace no permite acceso." }))
      .toEqual({ decision: "request_correction", note: "El enlace no permite acceso." });
    expect(() => parseClientTaskDecision({ decision: "request_correction", note: "no" }))
      .toThrowError(expect.objectContaining({ code: "TASK_CORRECTION_NOTE_REQUIRED" }));
    expect(() => parseClientTaskDecision({ decision: "approve" }))
      .toThrowError(expect.objectContaining({ code: "INVALID_TASK_DECISION" }));
  });
});
