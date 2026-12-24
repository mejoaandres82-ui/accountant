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
- POST /api/v1/orgs/:orgId/treasury/syncfy/session — creates/reuses one Syncfy API user per legal entity, ensures the native webhook subscription and returns a short-lived Widget v3 session token.
- POST /api/v1/orgs/:orgId/treasury/syncfy/credentials/:credentialId/discover — verifies provider-user ownership and discovers masked account metadata.
- GET /api/v1/orgs/:orgId/treasury/syncfy/accounts?legalEntityId=... — lists Syncfy accounts and local mapping state without raw bank account numbers.
- POST /api/v1/orgs/:orgId/treasury/syncfy/accounts/map — binds a Syncfy provider account to an independently verified local bank account.
- POST /api/v1/orgs/:orgId/treasury/syncfy/credentials/:credentialId/revoke — revokes the authorization with Syncfy, terminates pending sync work and preserves the accounting history.
- POST /api/v1/integrations/syncfy/webhook/:secretPath — provider-native Syncfy webhook callback, protected by a high-entropy HTTPS callback path secret and provider-user-to-tenant checks.


## Automatic bank feed ingestion

Two feed paths are available:

- Generic providers can use the normalized HMAC webhook described in [AUTOMATIC_BANK_FEEDS.md](../../docs/AUTOMATIC_BANK_FEEDS.md).
- Syncfy has a native Widget v3 authorization flow, native webhook receiver, per-legal-entity provider user, account discovery/mapping, scheduled transaction synchronization and bounded retry inbox. The detailed flow and current provider security boundary are described in that document.

Protected Cloudflare Worker configuration for Syncfy:
- Secret BANK_FEED_SYNCFY_API_KEY: provider API key. Start with Syncfy sandbox credentials.
- Secret BANK_FEED_SYNCFY_WEBHOOK_URL: complete HTTPS callback URL with a random path secret of at least 32 URL-safe characters, ending in /api/v1/integrations/syncfy/webhook/{secret}.
- Variable BANK_FEED_SYNCFY_MODE: explicitly sandbox or production.

Syncfy public webhook documentation does not define an HMAC callback signature. Accountant therefore authenticates the callback using the unguessable HTTPS URL path secret, validates that the webhook id_user belongs to one active provider user/tenant, and checks the credential's id_user again before processing. The event inbox is not directly writable by the API runtime role. If Syncfy enables signed callbacks for the contracted account, add native signature verification as an additional check.

The scheduled Worker drains Syncfy callbacks every fifteen minutes and also queues a daily 24-hour catch-up for verified mapped accounts whose last successful sync is older than a day. A native callback contains event, id_user and endpoint arrays; the Worker validates those references, returns the Syncfy handshake acknowledgment, then re-reads credentials/accounts using a short-lived token scoped to that exact Syncfy user. The webhook's endpoint URLs are not fetched directly. Each provider movement is normalized and inserted through the existing treasury import boundary. Exact matches are proposals only; there is no journal posting. The user authorizes bank access once in the Syncfy widget; any later MFA/reauthentication must be completed by the account holder through the widget.

Syncfy's public developer documentation describes account/transaction updates up to daily and institution-dependent history (typically around 60 days). The 15-minute Cloudflare schedule processes events; it does not increase the bank/provider's own refresh frequency. CSV remains available for historical data outside provider coverage.

No provider API key, Syncfy session token, username, bank password, OTP, refresh token or complete account number is persisted. The portal receives a short-lived Syncfy session token solely to initialize the widget. No R2 or object-storage binding is required.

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
