# Production launch readiness — NODALTRA Accounting API (R2-free)

**Repository:** `mejoaandres82-ui/accountant`  
**Deployment unit:** `apps/api` → Cloudflare Worker `nodaltra-accounting-api`  
**Storage mode:** PostgreSQL native `bytea`; no R2 dependency.  
**Release class:** controlled technical foundation, not an operational accounting product.

## Implemented in GitHub

- OIDC/JWKS authentication using the existing NODALTRA Supabase Auth configuration.
- Server-side membership and permission checks with tenant context and FORCE RLS.
- PostgreSQL migrations 0001–0007, including M27, M28, runtime privilege boundaries and PostgreSQL-native document payload storage.
- Document intake with signature validation, 10 MiB cap, SHA-256, idempotency, transactional storage, audit and outbox.
- Document list and download endpoints with `document.read` / `document.read_own`, RLS and response hash verification.
- PostgreSQL 17 schema, RLS, tenant-isolation, permission and append-only audit tests.
- API typecheck/unit tests and a guarded manual Cloudflare deployment pipeline.

The API still implements only the foundation endpoints. It is not the full 28-module accounting application and does not include a client/accountant portal.

## Live Cloudflare configuration verified

The connected account has a deployed Worker named `nodaltra-api` and a Hyperdrive configuration named `nodaltra-postgres`. Its Hyperdrive origin is the existing Supabase PostgreSQL database, with the database login `nodaltra_app`. This is the canonical shared NODALTRA Postgres connection, not a newly created isolated database. The current Worker exposes plain-text `SUPABASE_URL` and `APP_ORIGIN`; the API uses Supabase Auth issuer/JWKS and audience `authenticated`.

The deployment pipeline now supports this existing Hyperdrive configuration after the explicit `ACCOUNTING_ALLOW_SHARED_HYPERDRIVE=true` workflow setting. Application data remains in NODALTRA-owned schemas with forced RLS. Before migration, the runner checks whether any of those application schemas already contain tables without a migration ledger. If so, it stops and requests schema/migration reconciliation; it does not overwrite an existing installation.

## Storage without R2

Cloudflare R2 is intentionally absent from the Worker config, preflight, runtime bindings and deployment workflow.

Document bytes are stored in `documents.document_storage_payloads` as PostgreSQL `bytea`, associated with a row in `documents.document_storage_objects`. The application caps a document at 10 MiB. Upload metadata, bytes, idempotency, audit and outbox event are inserted in one transaction. The API runtime role can SELECT/INSERT storage rows but cannot UPDATE/DELETE them. Every download checks file size and SHA-256 again.

This tradeoff avoids R2 and a separate storage resource, but it moves binary storage, backup and restore load to PostgreSQL. There is no application-layer envelope encryption in this implementation; it relies on provider-managed database encryption at rest and TLS in transit. Confirm provider encryption, backup retention, restore and deletion policy before ingesting customer tax/financial files. Do not accept a document until antimalware scanning and human review are implemented.

## GitHub Environment values

Create/maintain the Environment named `production`.

### Required secrets

| Secret | Purpose |
|---|---|
| `CLOUDFLARE_API_TOKEN` | Worker deployment + read access to current Worker settings and Hyperdrive |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare account ID |
| `ACCOUNTING_DATABASE_URL` | Direct TLS PostgreSQL migration-owner URL, same host/port/database as Hyperdrive |

The migration URL must use an administrative/migration role capable of creating schemas and roles. Do not use the restricted `nodaltra_app` runtime login for migrations.

### Optional variables / overrides

| Variable | Default / purpose |
|---|---|
| `ACCOUNTING_HYPERDRIVE_ID` | Defaults to the verified existing `nodaltra-postgres` Hyperdrive ID |
| `OIDC_ISSUER` | Defaults to `SUPABASE_URL + /auth/v1` from existing `nodaltra-api` plain-text settings |
| `OIDC_AUDIENCE` | Defaults to `authenticated` |
| `OIDC_JWKS_URL` | Defaults to `OIDC_ISSUER + /.well-known/jwks.json` |
| `CORS_ORIGINS` | Defaults to existing `APP_ORIGIN`; override with the real frontend HTTPS origin once the portal exists |
| `WORKER_BASE_URL` | Defaults by replacing `nodaltra-api` with `nodaltra-accounting-api` in the existing `APP_ORIGIN` |

The workflow deliberately sets `ACCOUNTING_ALLOW_SHARED_HYPERDRIVE=true` because this is the only Hyperdrive already provisioned in the connected Cloudflare account. If a separate accounting Hyperdrive is provisioned later, remove the shared override and set its ID.

## Runtime role gate

The Hyperdrive login currently reports as `nodaltra_app`. Migration 0007:
1. Creates a non-login stub role in ephemeral CI when the runtime login is not present.
2. Fails if the real `nodaltra_app` login is SUPERUSER or BYPASSRLS.
3. Grants membership in `nodaltra_api_runtime`.

Every API transaction executes `SET LOCAL ROLE nodaltra_api_runtime` before queries. The migration test verifies the role is neither privileged nor able to post journals directly.

## Deployment workflow

`.github/workflows/deploy-accounting-api.yml` is manual only and requires `confirm_production=true`. Steps:

1. Read the existing Hyperdrive and plain-text Supabase Auth settings; verify direct migration URL host/port/database match.
2. Render Wrangler config locally; do not print or retrieve secret values.
3. Run TypeScript checks and API unit tests.
4. Run `wrangler deploy --dry-run`.
5. Apply SQL migrations with a SHA-256 ledger.
6. Refuse first-time bootstrap if NODALTRA-owned schemas already contain tables without the ledger. This is a hard stop for reconciliation, not an invitation to force a migration.
7. Verify the expected schema and RLS coverage.
8. Deploy Worker and check `/health/live` and `/health/ready`.

The direct migration URL and Hyperdrive must point to the exact same Postgres origin. Do not change this workflow to use a different database or privileged runtime connection without a fresh review.

## Remaining release gates

- [ ] Confirm the live NODALTRA application schemas are empty or reconcile their existing tables/migrations. The automated runner refuses untracked pre-existing application schemas.
- [ ] Verify the actual `nodaltra_app` role flags in Supabase; migration 0007 fails closed if it is SUPERUSER/BYPASSRLS.
- [ ] Verify GitHub Environment secrets exist and are valid; they cannot be read back after creation.
- [ ] Deploy to staging and run authenticated end-to-end workflows.
- [ ] Add a customer/accountant portal; current work is API only.
- [ ] Implement antimalware scanning, document review and acceptance controls.
- [ ] Add accounting golden tests (balanced entries, close, reversals, duplicate invoices, rounding, tax rules, reconciliation) and accountant-reviewed cases.
- [ ] Implement remaining accounting modules and SAT/CFDI/bank/IMSS/payroll integrations.
- [ ] Complete backup/restore drill, penetration test, monitoring and incident runbooks.
- [ ] Complete full source ZIP import and OpenAPI reconciliation.

**Release rule:** green CI proves only the tested foundation. It does not certify tax/accounting correctness, the full module set, compliance or operational readiness. Do not onboard customers or use real taxpayer documents until the remaining release gates are closed.
