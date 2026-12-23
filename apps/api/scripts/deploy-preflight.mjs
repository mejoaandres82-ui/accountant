#!/usr/bin/env node
/**
 * Read-only preflight for the R2-free NODALTRA Accounting API.
 * OIDC issuer and JWKS are derived from the existing NODALTRA Supabase auth
 * configuration unless explicit production overrides are supplied.
 */
import fs from "node:fs";
import path from "node:path";

function optionalEnv(name) {
  return process.env[name]?.trim() || "";
}

function required(name, value) {
  if (!value) throw new Error(`Missing required production value: ${name}`);
  return value;
}

function httpsUrl(name, value) {
  let parsed;
  try { parsed = new URL(value); } catch { throw new Error(`${name} must be a valid HTTPS URL`); }
  if (parsed.protocol !== "https:") throw new Error(`${name} must use HTTPS`);
  return parsed;
}

async function cloudflareGet(accountId, token, resourcePath, label) {
  const response = await fetch(`https://api.cloudflare.com/client/v4/accounts/${accountId}/${resourcePath}`, {
    headers: { Authorization: `Bearer ${token}`, Accept: "application/json" }
  });
  let body;
  try { body = await response.json(); } catch { throw new Error(`${label} returned a non-JSON response (HTTP ${response.status})`); }
  if (!response.ok || body.success !== true) {
    const message = body.errors?.[0]?.message ?? `HTTP ${response.status}`;
    throw new Error(`${label} preflight failed: ${message}`);
  }
  return body.result;
}

function tomlString(value) {
  return JSON.stringify(value);
}

async function main() {
  const accountId = required("CLOUDFLARE_ACCOUNT_ID", optionalEnv("CLOUDFLARE_ACCOUNT_ID"));
  const token = required("CLOUDFLARE_API_TOKEN", optionalEnv("CLOUDFLARE_API_TOKEN"));
  const hyperdriveId = optionalEnv("ACCOUNTING_HYPERDRIVE_ID") || "a7f60e7c8b12487f9495c30585ff7d7f";
  const databaseUrlRaw = required("ACCOUNTING_DATABASE_URL", optionalEnv("ACCOUNTING_DATABASE_URL"));
  const allowSharedHyperdrive = process.env.ACCOUNTING_ALLOW_SHARED_HYPERDRIVE === "true";

  if (!/^[a-f0-9]{32}$/i.test(accountId)) throw new Error("CLOUDFLARE_ACCOUNT_ID must be a 32-character account ID.");
  if (!/^[a-f0-9]{32}$/i.test(hyperdriveId)) throw new Error("ACCOUNTING_HYPERDRIVE_ID must be a 32-character Hyperdrive ID.");

  // Read only plain-text vars from the existing API Worker. Never retrieve or
  // log secret values. Supabase publishable keys are not needed to validate JWTs.
  const existingSettings = await cloudflareGet(
    accountId, token, "workers/scripts/nodaltra-api/settings", "Existing NODALTRA API settings"
  );
  const bindings = existingSettings.bindings ?? [];
  const plain = Object.fromEntries(bindings
    .filter(binding => binding.type === "plain_text")
    .map(binding => [binding.name, String(binding.text ?? "")]));
  const supabaseUrl = required("SUPABASE_URL (plain-text binding on nodaltra-api)", plain.SUPABASE_URL);
  const appOrigin = required("APP_ORIGIN (plain-text binding on nodaltra-api)", plain.APP_ORIGIN);

  const issuer = optionalEnv("OIDC_ISSUER") || (supabaseUrl.replace(/\/$/, "") + "/auth/v1");
  const audience = optionalEnv("OIDC_AUDIENCE") || "authenticated";
  const jwksUrl = optionalEnv("OIDC_JWKS_URL") || (issuer.replace(/\/$/, "") + "/.well-known/jwks.json");
  const corsOrigins = optionalEnv("CORS_ORIGINS") || appOrigin;
  const appUrl = httpsUrl("APP_ORIGIN", appOrigin);
  let workerBaseUrl = optionalEnv("WORKER_BASE_URL");
  if (!workerBaseUrl) {
    const hostname = appUrl.hostname.replace(/^nodaltra-api(?=\.)/, "nodaltra-accounting-api");
    if (hostname === appUrl.hostname) throw new Error("Set WORKER_BASE_URL explicitly; APP_ORIGIN does not use the nodaltra-api workers.dev hostname.");
    workerBaseUrl = "https://" + hostname;
  }

  const issuerUrl = httpsUrl("OIDC_ISSUER", issuer);
  const jwks = httpsUrl("OIDC_JWKS_URL", jwksUrl);
  const workerUrl = httpsUrl("WORKER_BASE_URL", workerBaseUrl);
  if (!audience || audience.includes("__")) throw new Error("OIDC_AUDIENCE is not configured.");
  if (workerUrl.hostname === "localhost" || workerUrl.pathname !== "/" || workerUrl.search || workerUrl.hash) {
    throw new Error("WORKER_BASE_URL must be the exact HTTPS origin of the accounting API.");
  }

  const origins = corsOrigins.split(",").map(v => v.trim()).filter(Boolean);
  if (!origins.length) throw new Error("CORS_ORIGINS must include at least one exact HTTPS frontend origin.");
  for (const origin of origins) {
    const parsed = httpsUrl("CORS_ORIGINS entry", origin);
    if (parsed.origin !== origin || parsed.pathname !== "/" || parsed.search || parsed.hash) {
      throw new Error("Each CORS_ORIGINS entry must be an exact HTTPS origin without path, query, wildcard or fragment.");
    }
  }

  let databaseUrl;
  try { databaseUrl = new URL(databaseUrlRaw); } catch { throw new Error("ACCOUNTING_DATABASE_URL must be a PostgreSQL connection URL."); }
  if (!["postgres:", "postgresql:"].includes(databaseUrl.protocol)) throw new Error("ACCOUNTING_DATABASE_URL must use postgres:// or postgresql://.");
  const sslMode = databaseUrl.searchParams.get("sslmode");
  if (!["require", "verify-ca", "verify-full"].includes(sslMode)) {
    throw new Error("ACCOUNTING_DATABASE_URL must require TLS (sslmode=require, verify-ca or verify-full).");
  }
  const directDatabase = decodeURIComponent(databaseUrl.pathname.replace(/^\//, ""));
  if (!directDatabase) throw new Error("ACCOUNTING_DATABASE_URL must name the database configured in Hyperdrive.");

  const hyperdrive = await cloudflareGet(
    accountId, token, `hyperdrive/configs/${hyperdriveId}`, "NODALTRA Hyperdrive"
  );
  const allowedNames = allowSharedHyperdrive
    ? new Set(["nodaltra-accounting-postgres", "nodaltra-postgres"])
    : new Set(["nodaltra-accounting-postgres"]);
  if (!allowedNames.has(hyperdrive.name)) {
    throw new Error("Expected nodaltra-accounting-postgres. The existing nodaltra-postgres Hyperdrive is shared; allow it only via ACCOUNTING_ALLOW_SHARED_HYPERDRIVE=true after reviewing schema isolation.");
  }

  const origin = hyperdrive.origin ?? {};
  const originHost = String(origin.host ?? "").toLowerCase();
  const originDatabase = String(origin.database ?? "");
  if (!["postgres", "postgresql"].includes(String(origin.scheme ?? "").toLowerCase())) {
    throw new Error("The Hyperdrive origin must be PostgreSQL.");
  }
  if (!originHost || originHost !== databaseUrl.hostname.toLowerCase()) {
    throw new Error("ACCOUNTING_DATABASE_URL host does not match the Hyperdrive origin.");
  }
  if (Number(origin.port ?? 5432) !== Number(databaseUrl.port || 5432)) {
    throw new Error("ACCOUNTING_DATABASE_URL port does not match the Hyperdrive origin.");
  }
  if (!originDatabase || originDatabase !== directDatabase) {
    throw new Error("ACCOUNTING_DATABASE_URL database name does not match the Hyperdrive origin.");
  }

  const resolved = {
    OIDC_ISSUER: issuerUrl.toString().replace(/\/$/, ""),
    OIDC_AUDIENCE: audience,
    OIDC_JWKS_URL: jwks.toString(),
    CORS_ORIGINS: origins.join(","),
    WORKER_BASE_URL: workerUrl.toString().replace(/\/$/, "")
  };
  const githubEnv = process.env.GITHUB_ENV;
  if (githubEnv) {
    fs.appendFileSync(githubEnv, Object.entries(resolved).map(([key, value]) => `${key}=${value}`).join("\n") + "\n", "utf8");
  }

  const configPath = path.resolve("wrangler.toml");
  let config = fs.readFileSync(configPath, "utf8");
  const replacements = new Map([
    ["__ACCOUNTING_HYPERDRIVE_ID__", hyperdriveId],
    ["__OIDC_ISSUER__", resolved.OIDC_ISSUER],
    ["__OIDC_AUDIENCE__", resolved.OIDC_AUDIENCE],
    ["__OIDC_JWKS_URL__", resolved.OIDC_JWKS_URL],
    ["__CORS_ORIGINS__", resolved.CORS_ORIGINS]
  ]);
  for (const [placeholder, value] of replacements) {
    const tokenValue = JSON.stringify(placeholder);
    if (!config.includes(tokenValue)) throw new Error(`wrangler.toml is missing expected deployment placeholder ${placeholder}`);
    config = config.replace(tokenValue, tomlString(value));
  }
  if (/__[A-Z0-9_]+__/.test(config)) throw new Error("wrangler.toml still contains unresolved production placeholders.");
  fs.writeFileSync(configPath, config, "utf8");

  console.log("PRODUCTION_PREFLIGHT=PASS");
  console.log(`Hyperdrive origin/database match: verified (${hyperdrive.name}; credentials not displayed).`);
  console.log("R2: intentionally not used. Document payloads are stored in PostgreSQL.");
  console.log("OIDC issuer/JWKS and HTTPS CORS origins: resolved from the existing NODALTRA Supabase auth configuration or explicit overrides.");
  console.log("Worker base URL: " + resolved.WORKER_BASE_URL);
  console.log("wrangler.toml rendered for this deployment only.");
}

main().catch(error => {
  console.error(`PRODUCTION_PREFLIGHT=FAIL: ${error.message}`);
  process.exitCode = 1;
});
