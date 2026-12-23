import postgres, { type Sql } from "postgres";
import type { Env } from "./types";
import { HttpError } from "./errors";

let cached: { connectionString: string; client: Sql } | undefined;
export function getDb(env: Env): Sql {
  const connectionString = env.HYPERDRIVE?.connectionString;
  if (!connectionString) throw new HttpError(503, "DATABASE_NOT_CONFIGURED", "The database connection is not configured.");
  if (cached?.connectionString === connectionString) return cached.client;
  // Hyperdrive owns connection pooling; prepared statements are disabled for transaction pool compatibility.
  const client = postgres(connectionString, { max: 5, idle_timeout: 20, connect_timeout: 10, prepare: false, fetch_types: false, onnotice: () => undefined });
  cached = { connectionString, client };
  return client;
}

export function assertUuid(value: string): string {
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
  if (!uuid.test(value)) throw new HttpError(400, "INVALID_ID", "A valid UUID is required.");
  return value;
}
