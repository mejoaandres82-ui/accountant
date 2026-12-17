import type { Sql } from "postgres";

export interface HyperdriveBinding {
  connectionString: string;
}

export interface R2BucketBinding {
  put(
    key: string,
    value: ArrayBuffer | ArrayBufferView | string | ReadableStream,
    options?: {
      httpMetadata?: { contentType?: string; cacheControl?: string };
      customMetadata?: Record<string, string>;
    }
  ): Promise<unknown>;
  delete(key: string): Promise<void>;
}

export interface Env {
  HYPERDRIVE?: HyperdriveBinding;
  DOCUMENTS?: R2BucketBinding;
  OIDC_ISSUER?: string;
  OIDC_AUDIENCE?: string;
  OIDC_JWKS_URL?: string;
  CORS_ORIGINS?: string;
  MAX_DOCUMENT_BYTES?: string;
}

export interface AuthContext {
  subject: string;
  email?: string;
  tokenId?: string;
}

export interface DbContext {
  sql: Sql;
}
