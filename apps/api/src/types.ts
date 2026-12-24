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
  BANK_FEED_ALLOWED_PROVIDERS?: string;
  BANK_FEED_WEBHOOK_SECRET?: string;
  BANK_FEED_SYNCFY_API_KEY?: string;
  BANK_FEED_SYNCFY_WEBHOOK_URL?: string;
  BANK_FEED_SYNCFY_MODE?: string;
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
