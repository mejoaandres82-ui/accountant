# Production launch readiness — NODALTRA Accounting API

**Repository:** `mejoaandres82-ui/accountant`  
**Deployment unit:** `apps/api` → Cloudflare Worker `nodaltra-accounting-api`  
**Current release class:** controlled technical foundation; not an operational accounting product.

## What is implemented in GitHub

- OIDC/JWKS authentication and server-side tenant membership/permission checks.
- PostgreSQL migrations M27, M28 and security/runtime foundation.
- Private R2 document intake with size/type/signature checks, SHA-256, idempotency, quarantine, audit and outbox records.
- PostgreSQL 17 migration, schema, RLS, tenant-isolation, permission and append-only audit tests.
- API TypeScript and document validation tests.
- Manual Cloudflare deployment pipeline with resource, database and OIDC preflight.

The API currently exposes health, membership discovery, legal-entity listing, quarantined document intake, permission-aware document listing and document metadata detail. The `apps/portal` web workbench is implemented and CI-verified for OIDC/PKCE configuration, membership selection, document listing/detail and quarantine upload. It is not yet deployed or connected to a production identity provider.

## Production deployment safety gate

The workflow `.github/workflows/deploy-accounting-api.yml` is **manual only** and requires the `confirm_production=true` input. It runs against the GitHub Environment named `production`. The environment must hold these values:

### GitHub Environment secrets

| Secret | Purpose |
|---|---|
| `CLOUDFLARE_API_TOKEN` | Scoped Cloudflare API token for Worker deployment and reading Hyperdrive/R2 configuration |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare account identifier |
| `ACCOUNTING_DATABASE_URL` | Direct TLS PostgreSQL migration connection to the same dedicated database configured by Hyperdrive |

Never commit these values, put them in `wrangler.toml`, or paste them into issue comments.

### GitHub Environment variables

| Variable | Required value |
|---|---|
| `ACCOUNTING_HYPERDRIVE_ID` | ID of a dedicated Hyperdrive configuration named `nodaltra-accounting-postgres` |
| `OIDC_ISSUER` | HTTPS issuer URL of the production identity provider |
| `OIDC_AUDIENCE` | Exact audience expected by the Worker |
| `OIDC_JWKS_URL` | HTTPS JWKS endpoint for that issuer |
| `CORS_ORIGINS` | Comma-separated exact HTTPS frontend origins (including the production portal host); wildcard is rejected |
| `WORKER_BASE_URL` | HTTPS base URL of the deployed `nodaltra-accounting-api` Worker |

The preflight verifies the Hyperdrive configuration name, origin host and database against `ACCOUNTING_DATABASE_URL`; it refuses to reuse the existing shared `nodaltra-postgres` Hyperdrive. It also verifies the private R2 bucket exists and refuses to proceed if R2 is not enabled or the bucket is missing.

## Required Cloudflare resource state

1. Enable R2 for the account in the Cloudflare Dashboard. The current API response is error 10042 (“Please enable R2 through the Cloudflare Dashboard”); this is an account-level prerequisite, not something the repository can bypass.
2. Create the private bucket `nodaltra-accounting-documents`. Do not enable public bucket access or an `r2.dev` public domain.
3. Provision a **separate, empty PostgreSQL database** for accounting. Do not reuse `nodaltra-postgres` or another application's Supabase database.
4. Create Hyperdrive named `nodaltra-accounting-postgres` pointing at that dedicated database, with TLS enabled. Store only its opaque ID in the GitHub Environment variable. The direct migration URL must resolve to the same origin host and database; the preflight verifies that match.
5. Configure the production identity provider and register the portal as an OIDC public SPA client using Authorization Code + PKCE. Register the exact portal callback and logout URIs. The values must be the real production issuer/audience/JWKS and real frontend origin—not example placeholders.
6. Provision the first organization, legal entity, identity subject and active membership using a controlled administrative procedure. Self-service organization creation is not implemented.
7. Build `apps/portal` with its public `VITE_*` values and deploy the `dist/` output to the approved static host; set the exact deployed origin in `CORS_ORIGINS`.
8. Create the GitHub Environment `production`; enable required reviewers / deployment protection if the owner wants an approval gate. Add the secrets and variables in the tables above.

## What the workflow does

1. Validates the Cloudflare account token and dedicated Hyperdrive.
2. Confirms the migration URL points to the same dedicated Postgres origin/database, uses TLS, and has an empty schema on first bootstrap.
3. Checks that the private R2 bucket exists.
4. Renders the Wrangler configuration from environment variables without printing secret values.
5. Runs API typecheck and unit tests, then Wrangler dry-run.
6. Applies migrations in order with a ledger and SHA-256 checksum protection. It refuses to bootstrap a non-empty untracked database or modify the checksum of an already applied migration.
7. Deploys the Worker and checks `/health/live` and `/health/ready`.

The migration step is intended for a newly provisioned, dedicated, empty database. Backups and restore procedures are still required before any real customer data is accepted.

## Hard launch gates that remain open

- [ ] Import and verify all 80 original v4 and 26 original Trust ZIP contents in GitHub (the working migrations in this branch are not a substitute for the full original source archive).
- [ ] Reconcile the complete original 98-path / 105-operation OpenAPI contract with the currently consolidated contract.
- [ ] Implement and review all business modules, including journal workflows, close, tax, payroll, bank/CFDI and integrations.
- [ ] Complete organization/user provisioning, invitation and tenant administration; the portal currently requires an existing active membership.
- [ ] Deploy the portal static bundle to a controlled HTTPS host and verify real OIDC login and API CORS end to end.
- [ ] Integrate malware scanning and a reviewed accept/reject workflow. The portal can upload/list/read metadata, but current uploads remain quarantined and there is no download/preview route.
- [ ] Add accounting golden tests (balanced entries, period close, reversals, duplicate invoices, rounding, tax rules, reconciliation) and an accountant-reviewed test corpus.
- [ ] Add API contract/integration/E2E tests, backup/restore drill, security review/penetration testing, monitoring and incident runbooks.
- [ ] Verify actual OIDC claims, role provisioning, secret rotation and production CORS from a real staging environment.
- [ ] Complete a controlled staging deployment before production.

**Release rule:** a green CI run proves the foundation slice and the tested migration path only. It does not certify tax correctness, full accounting workflows, regulatory compliance or production readiness. Do not onboard customers or accept operational accounting records until the open launch gates are closed.
