# NODALTRA Accounting API — Foundation

This is the first executable API slice on top of the v4 database model. It implements a narrow, security-first pathway rather than claiming all 28 modules are already operational.

## Implemented routes

- GET /health/live — process liveness.
- GET /health/ready — checks PostgreSQL connectivity.
- GET /api/v1/me — lists organizations for the authenticated OIDC subject.
- GET /api/v1/orgs/:orgId/legal-entities — lists entities after membership and permission checks.
- POST /api/v1/orgs/:orgId/documents — validates PDF/XML/JPEG/PNG signatures, stores originals in private R2 and creates a quarantined record, idempotency record, audit event and outbox event atomically in PostgreSQL.

## Required environment

Configure a Cloudflare Hyperdrive binding named HYPERDRIVE and an R2 bucket binding named DOCUMENTS. Replace the placeholder Hyperdrive ID and bucket names in wrangler.toml.

Set secrets/vars:
- OIDC_ISSUER
- OIDC_AUDIENCE
- OIDC_JWKS_URL
- CORS_ORIGINS
- MAX_DOCUMENT_BYTES (optional; defaults to 10 MiB)

Create a database login separately and grant membership in the NOLOGIN group nodaltra_api_runtime. The login must not be superuser, schema owner or BYPASSRLS. Never put database credentials in this repository.

## Security boundaries

- The organization UUID in the URL selects a requested scope; it does not authorize access. The database function platform.establish_request_context validates the OIDC subject, active user, active organization and active membership before setting transaction-local tenant context.
- Authorization is checked server-side using platform.has_permission.
- The API cannot create journal entries, approve/post journals, release payments or submit tax declarations.
- Uploads remain quarantined. This API does not claim to scan malware. Do not mark documents accepted until a scanner and review workflow are implemented and tested.
- R2 objects are private. Clients never receive storage credentials or direct storage access.
- XML files containing DTD/ENTITY declarations are rejected to mitigate XXE.
- Errors do not expose database diagnostics or stack traces.

## Not yet implemented

No identity-provider provisioning, organization registration UI, malware scanning service, OCR/CFDI validation, SAT/bank/IMSS connectors, posting endpoints or tax calculation endpoints are claimed by this foundation slice.
