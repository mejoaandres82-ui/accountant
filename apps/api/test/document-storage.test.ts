import { describe, expect, it } from "vitest";
import {
  assertSafeDocumentMimeType,
  sanitizeDocumentFilename,
  verifyDocumentPayloadIntegrity
} from "../src/document-storage";

describe("PostgreSQL document payload helpers", () => {
  it("sanitizes path traversal and response-header injection in download names", () => {
    expect(sanitizeDocumentFilename("../../invoice\\r\\nX-Evil: yes.pdf", "document.pdf"))
      .toBe("invoice__X-Evil_ yes.pdf");
  });

  it("uses a fallback name when the original name is empty or unsafe", () => {
    expect(sanitizeDocumentFilename("../../../", "document-123.pdf")).toBe("document-123.pdf");
  });

  it("verifies both stored payload length and SHA-256", async () => {
    const bytes = new TextEncoder().encode("%PDF-1.7");
    const digest = await crypto.subtle.digest("SHA-256", bytes);
    const sha256 = Array.from(new Uint8Array(digest), value => value.toString(16).padStart(2, "0")).join("");
    await expect(verifyDocumentPayloadIntegrity(bytes, sha256, bytes.byteLength)).resolves.toBe(true);
    await expect(verifyDocumentPayloadIntegrity(bytes, "0".repeat(64), bytes.byteLength)).resolves.toBe(false);
    await expect(verifyDocumentPayloadIntegrity(bytes, sha256, bytes.byteLength + 1)).resolves.toBe(false);
  });

  it("rejects executable or unknown stored MIME types", () => {
    expect(assertSafeDocumentMimeType("application/pdf")).toBe("application/pdf");
    expect(() => assertSafeDocumentMimeType("application/javascript")).toThrow();
  });
});
