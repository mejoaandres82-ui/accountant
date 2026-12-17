import { HttpError } from "./errors";

export interface ValidatedDocument {
  mimeType: "application/pdf" | "application/xml" | "image/jpeg" | "image/png";
  extension: "pdf" | "xml" | "jpg" | "png";
  bytes: Uint8Array;
  sha256: string;
  safeName: string;
}

const DEFAULT_MAX_BYTES = 10 * 1024 * 1024;

function safeFilename(name: string): string {
  const leaf = name.replace(/\\/g, "/").split("/").pop() ?? "upload";
  const cleaned = leaf.normalize("NFKC").replace(/[^a-zA-Z0-9._-]/g, "_").slice(0, 120);
  return cleaned || "upload";
}

export async function validateDocument(file: File, maxBytes = DEFAULT_MAX_BYTES): Promise<ValidatedDocument> {
  if (file.size < 1 || file.size > maxBytes) {
    throw new HttpError(413, "DOCUMENT_SIZE_NOT_ALLOWED", "The document is empty or exceeds the upload limit.");
  }

  const bytes = new Uint8Array(await file.arrayBuffer());
  let mimeType: ValidatedDocument["mimeType"];
  let extension: ValidatedDocument["extension"];

  if (bytes.length >= 5 && new TextDecoder().decode(bytes.slice(0, 5)) === "%PDF-") {
    mimeType = "application/pdf";
    extension = "pdf";
  } else if (bytes.length >= 8 &&
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
    bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a) {
    mimeType = "image/png";
    extension = "png";
  } else if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    mimeType = "image/jpeg";
    extension = "jpg";
  } else {
    let xmlText = "";
    try {
      // XML uploads are quarantined, but reject DTD/entity declarations anywhere in the document.
      xmlText = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    } catch {
      xmlText = "";
    }
    if (xmlText.trimStart().startsWith("<") && !/<!DOCTYPE|<!ENTITY/i.test(xmlText)) {
      mimeType = "application/xml";
      extension = "xml";
    } else {
      throw new HttpError(415, "UNSUPPORTED_DOCUMENT_TYPE", "Only PDF, XML, JPEG, and PNG documents are accepted.");
    }
  }

  const digest = await crypto.subtle.digest("SHA-256", bytes);
  const sha256 = Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
  return { mimeType, extension, bytes, sha256, safeName: safeFilename(file.name) };
}
