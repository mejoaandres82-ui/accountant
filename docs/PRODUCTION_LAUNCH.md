# Production launch readiness — NODALTRA Accounting OS

**Repository:** `mejoaandres82-ui/accountant`  
**API:** `apps/api` → Cloudflare Worker `nodaltra-accounting-api`  
**Portal:** `apps/portal` → static HTTPS hosting  
**Current release class:** no-object-storage customer-managed document references; not a complete accounting product.

## 1. Active storage decision

**Cloudflare R2 is intentionally outside the active scope and is not a launch prerequisite.** The company will not provision a bucket, bind R2, or incur object-storage charges until revenue or a dedicated budget justifies it.

The current document workflow:
- Customer keeps the original file in its own Google Drive, OneDrive, SharePoint, Dropbox or Box.
- Accountant OS stores a tenant-scoped reference URL and metadata only.
- The API never fetches, downloads, proxies, scans, previews or copies the original file.
- The accountant opens the external provider and confirms that access is restricted to authorized people.
- Reference status begins as `pending_review`.
- The old binary upload endpoint responds with `410 BINARY_UPLOAD_DISABLED`.

A customer-managed link can itself grant access. Do not use public “anyone with the link” sharing. Share with named users or a controlled group, use least privilege, and treat the stored URL as sensitive. Access revocation must be done in the customer's file provider.

This mode avoids a separate object-storage bill. It does **not** remove the need for a database for tenants, permissions, references and audit.

## 2. What is implemented

- OIDC/JWKS authentication and server-side organization membership/permission checks.
- PostgreSQL migrations M27, M28, security foundation and migration 0007 for customer-managed references.
- Reference registration with HTTPS/provider allowlist, tenant validation, legal-entity check, idempotency, audit and outbox.
- Permission-aware document workbench listing and detail, including external references.
- Tenant RLS for external reference records.
- PostgreSQL 17 migration, schema, RLS, tenant-isolation, permission and append-only audit tests.
- API TypeScript/unit tests and portal TypeScript/build workflow.
- Portal with OIDC/PKCE, organization/entity selection, reference registration, filters, pagination and detail drawer.
- Manual Cloudflare Worker deployment with dedicated Hyperdrive/database and OIDC/CORS preflight; no R2 check or binding.

The API does not implement all 28 accounting modules, journal posting, tax calculation/submission, payroll or bank integrations.

## 3. Deployment requirements (still required)

### GitHub Environment secrets

| Secret | Purpose |
|---|---|
| `CLOUDFLARE_API_TOKEN` | Scoped token for Worker deployment and Hyperdrive reads |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare account identifier |
| `ACCOUNTING_DATABASE_URL` | Direct TLS Postgres URL for checksummed migrations |

Never commit these values or paste them into GitHub issues.

### GitHub Environment variables

| Variable | Required value |
|---|---|
| `ACCOUNTING_HYPERDRIVE_ID` | ID of dedicated Hyperdrive named `nodaltra-accounting-postgres` |
| `OIDC_ISSUER` | Real HTTPS identity-provider issuer |
| `OIDC_AUDIENCE` | Exact access-token audience |
| `OIDC_JWKS_URL` | HTTPS JWKS endpoint |
| `CORS_ORIGINS` | Exact HTTPS portal origins; wildcard rejected |
| `WORKER_BASE_URL` | Exact HTTPS API Worker origin |

### Required infrastructure

1. Provision a separate PostgreSQL database for Accounting OS. Do not reuse another product's database or the shared `nodaltra-postgres` configuration.
2. Create dedicated Hyperdrive named `nodaltra-accounting-postgres` with TLS enabled.
3. Verify the direct migration URL resolves to the same database as Hyperdrive.
4. Configure a real OIDC provider and register the portal as a public SPA client using Authorization Code + PKCE.
5. Deploy the portal static build to an HTTPS origin and add that exact origin to API CORS.
6. Configure the GitHub Environment `production` and protected secrets/variables.
7. Provision the first organization, entity, user subject and active membership through a controlled administrative procedure; self-service provisioning is not yet implemented.

**No R2 bucket, R2 binding, R2 token permission or R2 spend is needed for this release mode.**

## 4. What the deployment workflow does

1. Validates Cloudflare access and the dedicated Hyperdrive configuration.
2. Confirms the migration URL matches the Hyperdrive origin/database and requires TLS.
3. Validates OIDC issuer/JWKS and exact HTTPS CORS origins.
4. Renders the Wrangler configuration without printing secrets.
5. Runs API typecheck and tests, then Wrangler dry-run.
6. Applies ordered migrations to a new dedicated empty database with SHA-256 migration checksums.
7. Deploys the Worker and checks `/health/live` and `/health/ready`.

The migration step refuses to bootstrap a non-empty, untracked database or modify checksums of already-applied migrations.

## 5. File reference security boundaries

- Supported hosts are limited to Google Drive, OneDrive, SharePoint, Dropbox and Box.
- Only HTTPS URLs are accepted; credentials embedded in the URL, custom ports and fragments are rejected.
- The API does not make outbound HTTP requests to the link. This avoids SSRF and avoids copying data from the customer's provider.
- Full source URLs are returned only from the authorized detail endpoint, not the list response, audit events, outbox or analytics.
- Links may contain provider-issued share tokens. Treat them as sensitive credentials.
- The customer must restrict access to named users/groups. Accountant OS does not verify provider ACLs or guarantee the file remains available.
- The external file is not malware-scanned or content-validated by Accountant OS.

## 6. Hard launch gates that remain open

- [ ] Import and verify the original 80 v4 + 26 Trust & Integrity files in GitHub; source ZIP hashes already validated locally, not yet committed/verified from a clean checkout.
- [ ] Reconcile the original 98-path / 105-operation OpenAPI contract and canonical module/task/control catalogs.
- [ ] Provision dedicated PostgreSQL and Hyperdrive.
- [ ] Configure real OIDC claims, token audience, membership provisioning and secret rotation.
- [ ] Deploy API and portal to controlled staging; run login → organization → legal entity → reference registration → list → detail.
- [ ] Validate cross-tenant and role-negative tests, including that external URLs never appear in list/audit/outbox payloads.
- [ ] Complete backup/restore drill, security review, incident runbooks and monitoring.
- [ ] Review privacy notices, processor/third-party data flow, link retention and deletion with counsel.
- [ ] Complete accounting golden tests and professional accounting review before offering accounting/tax automation.

Future R2 or another object-storage provider is a separate business decision requiring an approved budget, a documented storage adapter, malware scanning, retention/deletion policy and a new release gate. It is not part of the current product path.

**Release rule:** a green CI run validates the tested code paths only. It does not certify accounting correctness, tax compliance, security posture or production readiness.
