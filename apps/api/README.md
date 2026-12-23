# NODALTRA Accounting API — executable foundation

This is the first executable API slice on top of the v4 database model. It implements a narrow, security-first pathway rather than claiming all 28 modules are operational.

## Implemented routes

- GET /health/live — process liveness.
- GET /health/ready — checks PostgreSQL connectivity.
- GET /api/v1/me — lists organizations for the authenticated OIDC subject.
- GET /api/v1/orgs/:orgId/legal-entities — lists entities after membership and permission checks.
- POST /api/v1/orgs/:orgId/documents — validates PDF/XML/JPEG/PNG signatures, stores originals in private R2 and creates a quarantined record, idempotency record, audit event and outbox event atomically in PostgreSQL.

- GET /api/v1/orgs/:orgId/documents — permission-aware document workbench listing with status/type/entity filters, contributor own-document restriction, and bounded keyset pagination.
- GET /api/v1/orgs/:orgId/documents/:documentId — reads document metadata for an authorized organization member; contributors can read only their own uploads. Storage keys and object credentials are never returned.

## Required production environment

Production is configured through the GitHub Environment named `production`; do not commit real identifiers or credentials into this file or `wrangler.toml`.

**GitHub Environment secrets**
- `CLOUDFLARE_API_TOKEN`: narrowly scoped token for Workers deployment and Hyperdrive/R2 reads.
- `CLOUDFLARE_ACCOUNT_ID`: Cloudflare account ID.
- `ACCOUNTING_DATABASE_URL`: direct TLS Postgres URL used only to apply checksummed migrations.

**GitHub Environment variables**
- `ACCOUNTING_HYPERDRIVE_ID`: dedicated Hyperdrive ID; the configuration must be named `nodaltra-accounting-postgres`.
- `OIDC_ISSUER`, `OIDC_AUDIENCE`, `OIDC_JWKS_URL`: real production identity-provider metadata.
- `CORS_ORIGINS`: exact HTTPS origins, comma-separated; wildcard origins are rejected.
- `WORKER_BASE_URL`: exact HTTPS Worker origin used for post-deploy health checks.

The deploy preflight verifies that the dedicated Hyperdrive origin host/database match the direct migration URL, that TLS is required, and that the private R2 bucket `nodaltra-accounting-documents` exists. It refuses to reuse the shared `nodaltra-postgres` resource. See [production launch checklist](../../docs/PRODUCTION_LAUNCH.md).

## Local verification

```bash
npm install
npm run typecheck
npm test
node scripts/deploy-preflight.mjs # requires the production environment values
```

For a deliberate production release, the GitHub Actions workflow `.github/workflows/deploy-accounting-api.yml` requires a manual dispatch with `confirm_production=true`. It performs preflight, typecheck/tests, Wrangler dry-run, checksummed PostgreSQL migrations, Worker deploy, and liveness/readiness smoke checks.

The migration runner is designed for a newly provisioned, dedicated, empty database. It creates `public.nodaltra_schema_migrations`, records each migration's SHA-256, skips an already-applied identical migration, and refuses checksum drift or a non-empty untracked database.

## Security boundaries

- The organization UUID in the URL selects a requested scope; it does not authorize access. The database function `platform.establish_request_context` validates the OIDC subject, active user, active organization and active membership before setting transaction-local tenant context.
- Authorization is checked server-side using `platform.has_permission`.
- The API cannot create journal entries, approve/post journals, release payments or submit tax declarations.
- Customer-managed links remain `pending_review`; Accountant OS does not fetch, scan, preview, copy or store the referenced file. The accountant must verify provider permissions and access outside the API.
- R2 objects are private. Clients never receive storage credentials or direct storage access.
- XML files containing DTD/ENTITY declarations are rejected to mitigate XXE.
- Errors do not expose database diagnostics or stack traces.

## Not yet implemented

No customer/accountant UI, organization-registration UI, malware scanning service, OCR/CFDI validation, SAT/bank/IMSS connectors, posting endpoints or tax calculation endpoints are claimed by this foundation slice. Passing CI is not production certification.
