#!/usr/bin/env node
/**
 * Read-only production preflight for NODALTRA Accounting API.
 *
 * Checks an explicitly dedicated Hyperdrive and private R2 bucket, verifies
 * that the direct migration URL points to the same Postgres origin, validates
 * OIDC/CORS settings, and renders wrangler.toml locally. It never creates
 * Cloudflare resources or prints credentials.
 */
import fs from "node:fs";
import path from "node:path";

function requireEnv(name) {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required GitHub Environment value: ${name}`);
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
    const code = body.errors?.[0]?.code;
    if (label === "R2 bucket" && code === 10042) {
      throw new Error("R2 is not enabled for this Cloudflare account. Enable R2 in the Cloudflare Dashboard, create the private bucket nodaltra-accounting-documents, then rerun this preflight.");
    }
    const message = body.errors?.[0]?.message ?? `HTTP ${response.status}`;
    throw new Error(`${label} preflight failed: ${message}`);
  }
  return body.result;
}

function tomlString(value) {
  return JSON.stringify(value);
}

async function main() {
  const accountId = requireEnv("CLOUDFLARE_ACCOUNT_ID");
  const token = requireEnv("CLOUDFLARE_API_TOKEN");
  const hyperdriveId = requireEnv("ACCOUNTING_HYPERDRIVE_ID");
  const databaseUrlRaw = requireEnv("ACCOUNTING_DATABASE_URL");
  const issuer = requireEnv("OIDC_ISSUER");
  const audience = requireEnv("OIDC_AUDIENCE");
  const jwksUrl = requireEnv("OIDC_JWKS_URL");
  const corsOrigins = requireEnv("CORS_ORIGINS");
  const workerBaseUrl = requireEnv("WORKER_BASE_URL");

  if (!/^[a-f0-9]{32}$/i.test(accountId)) throw new Error("CLOUDFLARE_ACCOUNT_ID must be a 32-character account ID.");
  if (!/^[a-f0-9]{32}$/i.test(hyperdriveId)) throw new Error("ACCOUNTING_HYPERDRIVE_ID must be a 32-character Hyperdrive ID.");
  const issuerUrl = httpsUrl("OIDC_ISSUER", issuer);
  const jwks = httpsUrl("OIDC_JWKS_URL", jwksUrl);
  const workerUrl = httpsUrl("WORKER_BASE_URL", workerBaseUrl);
  if (!audience || audience.includes("__")) throw new Error("OIDC_AUDIENCE is not configured.");
  if (workerUrl.hostname === "localhost" || workerUrl.hostname.endsWith(".example.com") ||
      workerUrl.pathname !== "/" || workerUrl.search || workerUrl.hash) {
    throw new Error("WORKER_BASE_URL must be the exact HTTPS origin of the deployed accounting API.");
  }

  const origins = corsOrigins.split(",").map(v => v.trim()).filter(Boolean);
  if (!origins.length) throw new Error("CORS_ORIGINS must include at least one production frontend origin.");
  for (const origin of origins) {
    const parsed = httpsUrl("CORS_ORIGINS entry", origin);
    if (parsed.origin !== origin || parsed.pathname !== "/" || parsed.search || parsed.hash || origin === "https://*") {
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
  if (!directDatabase) throw new Error("ACCOUNTING_DATABASE_URL must name a dedicated database.");

  const hyperdrive = await cloudflareGet(
    accountId, token, `hyperdrive/configs/${hyperdriveId}`, "Accounting Hyperdrive"
  );
  if (hyperdrive.name !== "nodaltra-accounting-postgres") {
    throw new Error("Hyperdrive must be a dedicated configuration named nodaltra-accounting-postgres. Do not reuse nodaltra-postgres or a database shared with another application.");
  }
  const origin = hyperdrive.origin ?? {};
  const originHost = String(origin.host ?? "").toLowerCase();
  const originDatabase = String(origin.database ?? "");
  if (!["postgres", "postgresql"].includes(String(origin.scheme ?? "").toLowerCase())) {
    throw new Error("The accounting Hyperdrive origin must be PostgreSQL.");
  }
  if (!originHost || originHost !== databaseUrl.hostname.toLowerCase()) {
    throw new Error("ACCOUNTING_DATABASE_URL host does not match the dedicated Hyperdrive origin.");
  }
  const hyperdrivePort = Number(origin.port ?? 5432);
  const directPort = Number(databaseUrl.port || 5432);
  if (hyperdrivePort !== directPort) {
    throw new Error("ACCOUNTING_DATABASE_URL port does not match the dedicated Hyperdrive origin.");
  }
  if (!originDatabase || originDatabase !== directDatabase) {
    throw new Error("ACCOUNTING_DATABASE_URL database name does not match the dedicated Hyperdrive origin.");
  }

  const bucket = await cloudflareGet(
    accountId, token, "r2/buckets/nodaltra-accounting-documents", "R2 bucket"
  );
  if (bucket.name !== "nodaltra-accounting-documents") {
    throw new Error("The private R2 bucket name does not match the Worker binding.");
  }

  const configPath = path.resolve("wrangler.toml");
  let config = fs.readFileSync(configPath, "utf8");
  const replacements = new Map([
    ["__ACCOUNTING_HYPERDRIVE_ID__", hyperdriveId],
    ["__OIDC_ISSUER__", issuer],
    ["__OIDC_AUDIENCE__", audience],
    ["__OIDC_JWKS_URL__", jwks.toString()],
    ["__CORS_ORIGINS__", origins.join(",")]
  ]);
  for (const [placeholder, value] of replacements) {
    const tokenValue = JSON.stringify(placeholder);
    if (!config.includes(tokenValue)) throw new Error(`wrangler.toml is missing expected deployment placeholder ${placeholder}`);
    config = config.replace(tokenValue, tomlString(value));
  }
  if (/__[A-Z0-9_]+__/.test(config)) throw new Error("wrangler.toml still contains unresolved production placeholders.");
  fs.writeFileSync(configPath, config, "utf8");

  console.log("PRODUCTION_PREFLIGHT=PASS");
  console.log("Dedicated Hyperdrive origin/database match: verified (credentials not displayed).");
  console.log("Private R2 bucket: verified.");
  console.log("OIDC issuer/JWKS and exact HTTPS CORS origins: validated.");
  console.log("wrangler.toml rendered for this deployment only.");
}

main().catch(error => {
  console.error(`PRODUCTION_PREFLIGHT=FAIL: ${error.message}`);
  process.exitCode = 1;
});
