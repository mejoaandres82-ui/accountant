import { describe, expect, it } from "vitest";
import { parseDocumentListQuery } from "../src/document-query";

const entityId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const documentId = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";

describe("document list query", () => {
  it("uses a bounded default page size", () => {
    expect(parseDocumentListQuery(new URL("https://accounting.invalid/api/v1/orgs/x/documents"))).toMatchObject({
      limit: 25,
      status: null,
      documentType: null,
      legalEntityId: null,
      beforeCreatedAt: null,
      beforeId: null
    });
  });

  it("accepts supported filters and a stable keyset cursor", () => {
    const url = new URL("https://accounting.invalid/api/v1/orgs/x/documents");
    url.searchParams.set("limit", "50");
    url.searchParams.set("status", "quarantined");
    url.searchParams.set("documentType", "invoice");
    url.searchParams.set("legalEntityId", entityId);
    url.searchParams.set("before", `2026-12-22T12:00:00.000Z|${documentId}`);

    expect(parseDocumentListQuery(url)).toEqual({
      limit: 50,
      status: "quarantined",
      documentType: "invoice",
      legalEntityId: entityId,
      beforeCreatedAt: "2026-12-22T12:00:00.000Z",
      beforeId: documentId
    });
  });

  it("rejects unbounded or malformed limits", () => {
    for (const limit of ["0", "-1", "101", "1.5", "NaN"]) {
      const url = new URL("https://accounting.invalid");
      url.searchParams.set("limit", limit);
      expect(() => parseDocumentListQuery(url)).toThrowError(expect.objectContaining({ code: "INVALID_QUERY_PARAMETER" }));
    }
  });

  it("rejects unsupported status and document types", () => {
    for (const [key, value] of [["status", "pending"], ["documentType", "tax_return"]] as const) {
      const url = new URL("https://accounting.invalid");
      url.searchParams.set(key, value);
      expect(() => parseDocumentListQuery(url)).toThrowError(expect.objectContaining({ code: "INVALID_QUERY_PARAMETER" }));
    }
  });

  it("rejects malformed entity IDs and cursors", () => {
    const badEntity = new URL("https://accounting.invalid");
    badEntity.searchParams.set("legalEntityId", "not-a-uuid");
    expect(() => parseDocumentListQuery(badEntity)).toThrowError(expect.objectContaining({ code: "INVALID_QUERY_PARAMETER" }));

    for (const cursor of ["broken", "2026-12-22T12:00:00Z|bad-id", "not-a-date|" + documentId]) {
      const url = new URL("https://accounting.invalid");
      url.searchParams.set("before", cursor);
      expect(() => parseDocumentListQuery(url)).toThrowError(expect.objectContaining({ code: "INVALID_CURSOR" }));
    }
  });
});
