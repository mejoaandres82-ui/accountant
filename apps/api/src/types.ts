import type { Sql } from "postgres";

export interface HyperdriveBinding {
  connectionString: string;
}

export interface Env {
  HYPERDRIVE?: HyperdriveBinding;
  OIDC_ISSUER?: string;
  OIDC_AUDIENCE?: string;
  OIDC_JWKS_URL?: string;
  CORS_ORIGINS?: string;
}

export interface AuthContext {
  subject: string;
  email?: string;
  emailVerified: boolean;
  displayName?: string;
  tokenId?: string;
}

export interface DbContext {
  sql: Sql;
}
