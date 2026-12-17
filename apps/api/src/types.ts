import type { Sql } from "postgres";

export interface Env {
  HYPERDRIVE?: Hyperdrive;
  DOCUMENTS?: R2Bucket;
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

export interface DbContext { sql: Sql; }
