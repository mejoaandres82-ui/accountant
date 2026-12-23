import { describe, expect, it } from "vitest";
import { parseExternalDocumentReference } from "../src/external-document-reference";

const entityId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";

describe("customer-managed document references", () => {
  it("accepts private HTTPS links from supported providers", () => {
    const providers = [
      ["https://drive.google.com/file/d/abc/view", "google_drive"],
      ["https://docs.google.com/document/d/abc/edit", "google_drive"],
      ["https://1drv.ms/b/s!example", "microsoft_onedrive"],
      ["https://team.sharepoint.com/:x:/r/sites/finance/Shared%20Documents/file.xlsx", "microsoft_sharepoint"],
      ["https://www.dropbox.com/s/example/invoice.pdf?dl=0", "dropbox"],
      ["https://app.box.com/file/123", "box"]
    ] as const;

    for (const [sourceUrl, sourceProvider] of providers) {
      expect(parseExternalDocumentReference({
        sourceUrl,
        sourceProvider,
        displayName: "Factura diciembre",
        documentType: "invoice",
        legalEntityId: entityId
      })).toMatchObject({ sourceUrl, sourceProvider, displayName: "Factura diciembre", documentType: "invoice" });
    }
  });

  it("rejects HTTP, credentials, custom ports and fragments", () => {
    const invalid = [
      "http://drive.google.com/file/d/abc",
      "https://user:pass@drive.google.com/file/d/abc",
      "https://drive.google.com:8443/file/d/abc",
      "https://drive.google.com/file/d/abc#preview"
    ];

    for (const sourceUrl of invalid) {
      expect(() => parseExternalDocumentReference({ sourceUrl, displayName: "Factura" }))
        .toThrowError();
    }
  });

  it("rejects unknown domains rather than allowing arbitrary external URLs", () => {
    expect(() => parseExternalDocumentReference({
      sourceUrl: "https://example.org/customer-file",
      displayName: "Factura"
    })).toThrowError(expect.objectContaining({ code: "DOCUMENT_PROVIDER_NOT_SUPPORTED" }));
  });

  it("validates entity IDs and labels", () => {
    expect(() => parseExternalDocumentReference({
      sourceUrl: "https://drive.google.com/file/d/abc/view",
      displayName: "Factura",
      legalEntityId: "not-a-uuid"
    })).toThrowError(expect.objectContaining({ code: "INVALID_LEGAL_ENTITY_ID" }));

    expect(() => parseExternalDocumentReference({
      sourceUrl: "https://drive.google.com/file/d/abc/view",
      displayName: " ".repeat(181)
    })).toThrowError(expect.objectContaining({ code: "INVALID_DOCUMENT_NAME" }));
  });
});
