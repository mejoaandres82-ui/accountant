# NODALTRA Accounting API — executable foundation

This is the first executable API slice on top of the v4 database model. It implements a narrow, security-first pathway rather than claiming all 28 modules are operational.

## Implemented routes

- GET /health/live — process liveness.
- GET /health/ready — checks PostgreSQL connectivity.
- GET /api/v1/me — lists organizations for the authenticated OIDC subject.
- GET /api/v1/orgs/:orgId/legal-entities — lists entities after membership and permission checks.
- POST /api/v1/orgs/:orgId/document-references — records a private HTTPS link to a customer-managed file (Google Drive, OneDrive, SharePoint, Dropbox or Box), with provider allowlist, entity/tenant checks, idempotency, audit and outbox.
- POST /api/v1/orgs/:orgId/documents — returns 410 BINARY_UPLOAD_DISABLED. No file bytes are uploaded or stored until the company funds an approved storage service.

- POST /api/v1/orgs/:orgId/integrations/nodaltra-agro — owner/admin creates or rotates one credential mapped to a specific Agro tenant and active legal entity; the raw token is returned once.
- GET /api/v1/orgs/:orgId/integrations/nodaltra-agro — lists mapped connections without token material.
- POST /api/v1/orgs/:orgId/integrations/nodaltra-agro/revoke — revokes one mapped Agro tenant connection.
- GET /api/v1/integrations/nodaltra-agro/status?sourceTenantId=:uuid — verifies that the one-time machine token is active and mapped to the exact Agro workspace; returns only its Accountant organization/legal-entity IDs.
- POST /api/v1/integrations/nodaltra-agro/events — machine-to-machine event intake using the per-tenant bearer token; accepted events are idempotent and create captured economic events plus draft transactions only.


- GET /api/v1/orgs/:orgId/documents — permission-aware document workbench listing with status/type/entity filters, contributor own-document restriction, and bounded keyset pagination.
- GET /api/v1/orgs/:orgId/documents/:documentId — reads document metadata for an authorized organization member; contributors can read only their own uploads. Storage keys and object credentials are never returned.

- GET /api/v1/orgs/:orgId/treasury/bank-feed-connections?legalEntityId=... — lists automatic feed connection status without exposing provider references.
- POST /api/v1/orgs/:orgId/treasury/bank-feed-connections — registers an already-authorized provider link; requires a verified bank account, consent reference and accounts/transactions scopes.
- POST /api/v1/integrations/bank-feeds/:providerCode/events — accepts HMAC-signed normalized movements, deduplicates events/transactions and proposes exact reconciliation matches; no journal posting.

## Automatic bank feed ingestion

The provider-neutral, signed push-ingestion contract is documented in [AUTOMATIC_BANK_FEEDS.md](../../docs/AUTOMATIC_BANK_FEEDS.md).

Optional protected Worker configuration:
- Worker variable BANK_FEED_ALLOWED_PROVIDERS: comma-separated provider slugs approved after institution coverage and contractual review. Empty by default.
- Worker secret BANK_FEED_WEBHOOK_SECRET: HMAC-SHA256 secret for the canonical provider bridge. Never commit it.

Connection registration accepts only provider-issued opaque connection/account references and customer consent metadata. It never accepts bank usernames, passwords, provider API keys or access/refresh tokens. Webhook ingestion requires the linked Accountant bank account to be verified. Events are authenticated, timestamp-limited and idempotent. Exact one-to-one matches may be proposed; everything else requires review, and the general ledger is never changed.

The implemented boundary is automatic push ingestion. The vendor-specific Connect Widget, customer authorization start/callback adapter, provider-native webhook translator and polling/backfill client are not yet included. Do not enable a provider until its Mexican bank coverage, technical interface, consent/revocation flow, commercial scope and permitted accounting use are confirmed. CSV import remains a fallback until that adapter is delivered and verified.

## Required production environment

Production is configured through the GitHub Environment named `production`; do not commit real identifiers or credentials into this file or `wrangler.toml`.

**GitHub Environment secrets**
- `CLOUDFLARE_API_TOKEN`: narrowly scoped token for Workers deployment and Hyperdrive reads.
- `CLOUDFLARE_ACCOUNT_ID`: Cloudflare account ID.
- `ACCOUNTING_DATABASE_URL`: direct TLS Postgres URL used only to apply checksummed migrations; the migration identity is distinct from the Hyperdrive application login.

**GitHub Environment variables**
- `ACCOUNTING_HYPERDRIVE_ID`: dedicated Hyperdrive ID; the configuration must be named `nodaltra-accounting-postgres`.
- `OIDC_ISSUER`, `OIDC_AUDIENCE`, `OIDC_JWKS_URL`: real production identity-provider metadata.
- `CORS_ORIGINS`: exact HTTPS origins, comma-separated; wildcard origins are rejected.
- `WORKER_BASE_URL`: exact HTTPS Worker origin used for post-deploy health checks.

The deploy preflight verifies that the dedicated Hyperdrive origin host/database match the direct migration URL, TLS is required, and Hyperdrive uses `nodaltra_accounting_login`. The login inherits `nodaltra_api_runtime`; the latter remains `NOLOGIN`. The workflow refuses to reuse the shared `nodaltra-postgres` resource. R2 is neither bound nor checked. See [production launch checklist](../../docs/PRODUCTION_LAUNCH.md).

## Local verification

```bash
npm install
npm run typecheck
npm test
node scripts/deploy-preflight.mjs # requires the production environment values
```

For a deliberate production release, the GitHub Actions workflow `.github/workflows/deploy-accounting-api.yml` requires a manual dispatch with `confirm_production=true`. It performs preflight, typecheck/tests, Wrangler dry-run, checksummed PostgreSQL migrations, Worker deploy, and liveness/readiness smoke checks.

After migrations, `scripts/bootstrap-runtime-role.sh` grants the separate least-privilege Hyperdrive login membership in `nodaltra_api_runtime` and verifies its safe role attributes. The migration runner is designed for a newly provisioned, dedicated, empty database. It creates `public.nodaltra_schema_migrations`, records each migration's SHA-256, skips an already-applied identical migration, and refuses checksum drift or a non-empty untracked database.

## Security boundaries

- The organization UUID in the URL selects a requested scope; it does not authorize access. The database function `platform.establish_request_context` validates the OIDC subject, active user, active organization and active membership before setting transaction-local tenant context.
- Authorization is checked server-side using `platform.has_permission`.
- The API cannot create journal entries, approve/post journals, release payments or submit tax declarations. NODALTRA Agro ingestion creates only captured economic events and draft transactions; it never generates journals or performs tax treatment.
- The API does not fetch or proxy customer-managed URLs. It validates allowed HTTPS hosts only; the provider's own ACL controls file access.
- Customer-managed links remain `pending_review`; Accountant OS does not fetch, scan, preview, copy or store the referenced file. The accountant must verify provider permissions and access outside the API.
- Full external URLs are treated as sensitive: they are returned only from an authorized detail response, never included in list responses, audit metadata, outbox payloads or logs.
- Errors do not expose database diagnostics or stack traces.

## Not yet implemented

No organization self-registration, file download/preview, file malware scanning/OCR, CFDI validation, SAT/bank/IMSS connectors, posting endpoints or tax calculation endpoints are claimed by this foundation slice. NODALTRA Agro ingestion is limited to four explicitly typed MXN event classes and remains pending professional review. The source file remains in the customer's provider and is not inspected by Accountant OS. Passing CI is not production certification.
