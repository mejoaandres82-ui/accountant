const SAFE_DOCUMENT_MIME_TYPES = new Set([
  "application/pdf",
  "application/xml",
  "image/jpeg",
  "image/png"
]);

export function sanitizeDocumentFilename(input: string, fallback: string): string {
  const leaf = input.replace(/\\/g, "/").split("/").pop() ?? "";
  const safe = leaf.normalize("NFKC")
    .replace(/[\\r\\n"\\u0000-\\u001f\\u007f]/g, "_")
    .replace(/[^a-zA-Z0-9._ -]/g, "_")
    .replace(/^[. ]+|[. ]+$/g, "")
    .slice(0, 120);
  return safe || fallback;
}

export async function verifyDocumentPayloadIntegrity(
  content: Uint8Array,
  expectedSha256: string,
  expectedByteSize: number
): Promise<boolean> {
  if (!Number.isSafeInteger(expectedByteSize) || content.byteLength !== expectedByteSize) return false;
  const digest = await crypto.subtle.digest("SHA-256", content);
  const actual = Array.from(new Uint8Array(digest), value => value.toString(16).padStart(2, "0")).join("");
  return actual === expectedSha256.trim().toLowerCase();
}

export function assertSafeDocumentMimeType(mimeType: string): string {
  if (!SAFE_DOCUMENT_MIME_TYPES.has(mimeType)) {
    throw new Error("Stored document MIME type is outside the allowed document set.");
  }
  return mimeType;
}
