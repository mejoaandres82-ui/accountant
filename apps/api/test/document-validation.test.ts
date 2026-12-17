import { describe, expect, it } from "vitest";
import { validateDocument } from "../src/document-validation";

function upload(name: string, bytes: number[]): File {
  return new File([new Uint8Array(bytes)], name, { type: "application/octet-stream" });
}

describe("document intake validation", () => {
  it("accepts a PDF based on magic bytes rather than the declared MIME type", async () => {
    const result = await validateDocument(upload("invoice.bin", [0x25,0x50,0x44,0x46,0x2d,0x31]));
    expect(result.mimeType).toBe("application/pdf");
    expect(result.extension).toBe("pdf");
    expect(result.sha256).toMatch(/^[a-f0-9]{64}$/);
  });

  it("accepts PNG signatures", async () => {
    const result = await validateDocument(upload("image.txt", [0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a]));
    expect(result.mimeType).toBe("image/png");
  });

  it("rejects unsupported binaries", async () => {
    await expect(validateDocument(upload("file.exe", [0x4d,0x5a,0x00,0x00])))
      .rejects.toMatchObject({ status: 415, code: "UNSUPPORTED_DOCUMENT_TYPE" });
  });

  it("rejects XML external entity declarations", async () => {
    const value = new TextEncoder().encode('<!DOCTYPE x [<!ENTITY ext SYSTEM "file:///etc/passwd">]><x>&ext;</x>');
    await expect(validateDocument(new File([value], "evil.xml")))
      .rejects.toMatchObject({ status: 415, code: "UNSUPPORTED_DOCUMENT_TYPE" });
  });

  it("rejects oversized documents", async () => {
    await expect(validateDocument(upload("large.pdf", [0x25,0x50,0x44,0x46,0x2d]), 4))
      .rejects.toMatchObject({ status: 413, code: "DOCUMENT_SIZE_NOT_ALLOWED" });
  });
});
