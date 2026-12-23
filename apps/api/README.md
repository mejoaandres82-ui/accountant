# NODALTRA Accounting API — executable foundation

API Worker de alcance deliberadamente acotado: identidad, tenant, entidades legales y recepción/revisión documental inicial. No afirma implementar todos los 28 módulos contables.

## Routes

- `GET /health/live` — liveness del Worker.
- `GET /health/ready` — conectividad PostgreSQL usando el rol restringido.
- `GET /api/v1/me` — organizaciones y membresías del sujeto OIDC.
- `GET /api/v1/orgs/:orgId/legal-entities` — entidades legales con contexto de organización y permiso.
- `POST /api/v1/orgs/:orgId/documents` — valida firma PDF/XML/JPEG/PNG, tamaño, SHA-256 e idempotencia; guarda metadata, bytes, auditoría y evento outbox en una sola transacción PostgreSQL; estado inicial `quarantined`.
- `GET /api/v1/orgs/:orgId/documents` — lista documentos que el usuario puede consultar.
- `GET /api/v1/orgs/:orgId/documents/:documentId/content` — descarga un documento autorizado y vuelve a verificar tamaño y SHA-256 antes de responder.

## Storage mode without R2

Document bytes are stored in `documents.document_storage_payloads` as PostgreSQL `bytea`, linked to `documents.document_storage_objects`. The limit is 10 MiB per document. R2 is not configured, called, or required.

All upload records, binary payloads, audit records, outbox events and idempotency reservation are committed in the same PostgreSQL transaction. The API cannot update/delete stored payloads through its runtime role. Downloads are always `attachment`, `private, no-store`, and hash-verified.

This mode avoids another storage service but increases PostgreSQL backup/restore and storage load. It relies on the database provider's at-rest encryption policy; this repository does not perform application-layer envelope encryption. Verify the provider's encryption, retention and restore guarantees before accepting real customer documents. Malware scanning/review is not implemented; all uploads remain quarantined.

## Runtime identity and database permissions

- OIDC validation uses the existing NODALTRA Supabase Auth issuer, audience `authenticated` and JWKS endpoint; the deploy preflight resolves the plain-text `SUPABASE_URL` from the existing `nodaltra-api` Worker. Secret values are never read or logged.
- The existing Hyperdrive login is `nodaltra_app`. Migration 0007 rejects this login if it is SUPERUSER or BYPASSRLS, then grants membership in `nodaltra_api_runtime`.
- Every API database transaction executes `SET LOCAL ROLE nodaltra_api_runtime` before accessing application data. This makes the grants and forced tenant RLS the effective runtime boundary.
- The migration runner will not bootstrap if any NODALTRA-owned application schema already contains tables without a migration ledger. It does not treat Supabase's unrelated `auth`, `storage`, `public` or system tables as application migrations.

## Environment and deployment

Production uses the GitHub Environment `production`.

**Required secret values**
- `CLOUDFLARE_API_TOKEN` — token scoped to read Worker settings/Hyperdrive and deploy the Worker.
- `CLOUDFLARE_ACCOUNT_ID`.
- `ACCOUNTING_DATABASE_URL` — direct TLS Postgres URL for the migration owner, matching the existing Hyperdrive host, port and database. The migration connection needs privileges to create the NODALTRA schemas/roles and apply the SQL migrations; do not use the restricted runtime login.

**Optional GitHub Environment overrides**
- `ACCOUNTING_HYPERDRIVE_ID` (defaults to the verified existing `nodaltra-postgres` Hyperdrive ID).
- `OIDC_ISSUER`, `OIDC_AUDIENCE`, `OIDC_JWKS_URL`.
- `CORS_ORIGINS`.
- `WORKER_BASE_URL`.

When the OIDC/CORS/Worker URL overrides are omitted, the preflight reads only plain-text `SUPABASE_URL` and `APP_ORIGIN` from the current `nodaltra-api` Worker, derives the Supabase issuer/JWKS/audience, and computes `https://nodaltra-accounting-api.koffein.workers.dev`. It never retrieves secret bindings.

The production workflow is manual and requires `confirm_production=true`. It performs preflight, typecheck, unit tests, Wrangler dry-run, checksummed PostgreSQL migrations, schema/RLS assertions, deploy and liveness/readiness smoke tests.

The migration runner creates `public.nodaltra_schema_migrations` on first install, records each SHA-256, skips identical applied migrations, rejects checksum drift and refuses to bootstrap if NODALTRA-owned schemas contain untracked tables.

## Local verification

```bash
npm install
npm run typecheck
npm test
```

## Security limits and not-yet-implemented functionality

The organization UUID in the URL never authorizes a request by itself. The database validates the OIDC subject, active user, active organization and membership before tenant context is set. Permissions are evaluated with `platform.has_permission`.

No customer/accountant UI, organization registration, malware scanning, OCR/CFDI validation, SAT/bank/IMSS connectors, journal posting endpoints or tax calculation endpoints are implemented. Do not accept or mark customer documents as accounting-ready until malware scanning, professional review, retention, backup/restore and security gates are closed.
