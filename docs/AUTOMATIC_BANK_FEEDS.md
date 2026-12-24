# Automatic bank feeds — Syncfy Open Data

## Operational result

The Accountant portal now contains a native Syncfy connection flow. A customer authorizes a bank inside Syncfy Widget v3. Accountant OS creates one Syncfy API user per legal entity, then associates each authorized Syncfy credential/account with a separately verified local bank account. Syncfy notifications trigger server-side discovery and transaction synchronization; the customer does not upload a CSV for each period.

The original CSV flow remains a fallback for institutions not covered by the provider and for historical statements that the feed cannot retrieve.

The implementation does not create or post journal entries, initiate payments, or perform tax filing. It imports movements into the treasury subledger and proposes only exact, unique matches for professional review.

## Native provider flow

1. An authorized accountant opens the **Conectar banco o institución · Syncfy** panel for a legal entity.
2. Accountant API creates or reuses that entity's Syncfy user using an opaque external reference. It obtains a short-lived Syncfy session token and ensures the API-key-owned webhook is configured.
3. The browser opens Syncfy Widget v3 for Mexico in Spanish. The account holder enters institution credentials and completes any MFA challenge directly inside the Syncfy widget. Accountant OS does not receive, proxy, log or store the bank username, password, OTP or Syncfy session token.
4. Widget success returns a Syncfy credential ID. Accountant API verifies that the credential belongs to the Syncfy user for the active legal entity, discovers its accounts and persists provider IDs plus masked metadata only.
5. The accountant maps each provider account to a local bank account that is already independently verified. Currency must match. If Syncfy does not disclose a currency, the accountant must confirm the currency from the bank portal/statement as a one-time onboarding step. If Syncfy exposes the last four digits, they must match the local masked account reference.
6. Syncfy sends credential_create, credential_update and refresh notifications. The native callback carries event, id_user and endpoint arrays (credential/accounts/transactions); Accountant validates those resource references and returns the documented handshake response. It does not assume a flat id_credential field is always present.
7. Every fifteen minutes a scheduled Worker claims pending events and fetches the current credential/account/transaction snapshot using a short-lived token scoped to that Syncfy user. It does not fetch arbitrary URLs from the webhook. The event is only a trigger; the provider's current API state is re-read and tenant-bound before ingestion.
8. The same scheduler queues a daily 24-hour catch-up for verified mapped accounts whose last successful sync is older than one day, recovering a missed webhook. Repeated notifications, catch-up events and transaction pages are idempotent. Failed jobs retry with backoff and eventually move to a dead-letter state.

One Syncfy user is created per NODALTRA legal entity; multiple institutions and credentials may belong to that user. Provider user, credential and account identifiers are scoped to the tenant/legal entity in PostgreSQL.

## Current coverage evidence

Syncfy's public Open Data product describes read-only personal and business bank aggregation with transaction descriptions, amounts, dates, references, currency, SPEI tracking and balance fields. Its public Mexico coverage currently lists business integrations including BBVA Empresas, Banorte Empresas, BancaNet Empresarial, Santander Empresas, HSBC Banca Empresas, Scotiabank Empresas and others. Coverage is institution/site-specific; an individual bank's presence on the coverage page does not guarantee that every customer's specific account, product or MFA flow is supported.

Syncfy's current public status page reports the API, Widget, Webhook and high-volume Mexican financial sites operational. This status is not an availability SLA.

References:
- Syncfy Open Data: https://syncfy.com/es/products/opendata/
- Syncfy Mexico coverage: https://syncfy.com/es/coverage/
- Syncfy Widget v3 announcement: https://www.syncfy.com/blog/syncfy-noticias/bienvenido-syncfywidget-v3-un-nuevo-nivel-de-integracion/
- Syncfy service status: https://status.syncfy.com/
- Syncfy developer documentation: https://syncfy.com/w/es/sync/public/app/(section:docs/mx/sync)

## Implemented API routes

- POST /api/v1/orgs/{orgId}/treasury/syncfy/session — authorizes the current member, creates/reuses the entity's provider user, ensures the Syncfy webhook subscription exists, and returns a short-lived session token for the browser widget. The token is never persisted.
- POST /api/v1/orgs/{orgId}/treasury/syncfy/credentials/{credentialId}/discover — verifies provider-user ownership, records safe credential metadata and discovers accounts.
- GET /api/v1/orgs/{orgId}/treasury/syncfy/accounts?legalEntityId={legalEntityId} — lists only masked provider account metadata and local mapping state.
- POST /api/v1/orgs/{orgId}/treasury/syncfy/accounts/map — links one provider account to one independently verified local bank account after currency and available suffix checks.
- POST /api/v1/orgs/{orgId}/treasury/syncfy/credentials/{credentialId}/revoke — revokes the credential at Syncfy, marks local links as revoked and moves pending webhook work to a terminal state. Historical treasury movements remain unchanged.
- POST /api/v1/integrations/syncfy/webhook/{secretPath} — receives Syncfy's native callback and queues the event after resolving id_user to its exact tenant/legal entity.
- Cloudflare scheduled event every fifteen minutes — claims webhook inbox rows, refreshes account/credential state, pulls changed transactions and retries recoverable failures.

The provider-independent HMAC event receiver remains available for other approved aggregators. Syncfy uses its native callback contract instead of pretending that Syncfy itself signs the generic HMAC envelope.

## Syncfy authentication and API behavior

The server uses Syncfy's Open Data API server-to-server:
- API key auth uses the provider's API key only in the Worker's protected secret store.
- POST /sessions creates a short-lived token scoped to one Syncfy user.
- Widget v3 receives that session token in the browser and supports a token-refresh callback to the Accountant API.
- /credentials, /accounts and /transactions are called by the Worker with the temporary session token; GET/DELETE semantics are sent through Syncfy's documented X-Http-Method-Override convention.
- Webhook registration uses the API-key-authenticated /webhooks resource for the events credential_create, credential_update and refresh.

The browser receives the temporary session token only after server-side membership and treasury.account.manage checks. The application never stores it.

## Webhook security boundary

The public Syncfy webhook contract documents callback events but does not document a cryptographic HMAC signature header. Therefore Accountant does **not** claim that native Syncfy notifications are HMAC-signed.

Instead, the registered HTTPS callback URL contains a cryptographically random path secret of at least 32 characters. The Worker compares that path secret in constant time, limits the body size, validates event type, the id_user and endpoint arrays, hashes the body, and inserts into a protected inbox using a SECURITY DEFINER function. The callback response includes the documented handshake acknowledgment. The inbox is not directly insertable or mutable by the API runtime role. A webhook's id_user must match an active Syncfy user already mapped to a tenant/legal entity. During processing, the Worker obtains a short-lived token scoped to that exact provider user, re-reads credentials, and checks that each returned credential belongs to that user before any account data is stored. The endpoint strings in the notification are validated for allowed Syncfy hosts/resources but are not fetched directly, preventing webhook-driven SSRF.

The URL path secret must be rotated if it is exposed. Cloudflare HTTP logs/analytics and vendor dashboards should not expose the secret path to broad audiences. If Syncfy makes signed webhook delivery available for the account, add that verification in addition to—not instead of—the tenant binding.

## Data and accounting controls

- No bank usernames, passwords, OTP/MFA responses, Syncfy API key, session token, refresh token or full bank account number is stored in PostgreSQL.
- Provider account numbers are reduced to a last-four-digit mask before persistence or portal display.
- Syncfy user, credential and account identifiers are tenant-bound and separately indexed.
- Provider account currency may be absent; no currency is guessed. The accountant must confirm it from independent evidence once before local account mapping.
- Transactions are normalized using decimal strings/minor units. Deleted provider transactions are skipped. Event and transaction deduplication prevents duplicate ledger-side movements.
- Syncfy's public developer documentation states that account/transaction information can refresh up to once per day and that historical transaction availability depends on the institution, typically around 60 days. The fifteen-minute Cloudflare schedule drains webhook work; it does not make a bank publish data faster than its provider refresh cadence. A daily catch-up protects against missed webhooks.
- Webhook queue uses FOR UPDATE SKIP LOCKED, retries, bounded page count and a dead-letter status.
- A transaction can only be proposed as a match when exactly one bank movement and one posted journal line share reference, signed amount and currency. Other cases remain for review.
- The API role cannot write journal entries or journal lines. All Syncfy ingestion ends in treasury movement rows/proposals only.
- No Cloudflare R2 or object-storage dependency is introduced.

## Required deployment configuration

Do not commit or share these values in chat. Configure them in the protected Cloudflare Worker environment:

- Secret BANK_FEED_SYNCFY_API_KEY: Syncfy sandbox key for staging initially. Replace only after a real institution pilot and signed commercial/data-processing terms.
- Secret BANK_FEED_SYNCFY_WEBHOOK_URL: complete HTTPS callback URL ending in /api/v1/integrations/syncfy/webhook/{random-path-secret}. Generate a URL-safe random secret with at least 32 characters. The complete URL is treated as secret because it contains the callback credential.
- Variable BANK_FEED_SYNCFY_MODE: explicitly sandbox or production; unset/other values disable session creation.

The API refuses to initialize Syncfy if any required value is absent or the callback URL is not HTTPS/has an insufficient path secret. The webhook is registered in Syncfy on first connection/session creation. The API_KEY and path secret must never be exposed to the portal.

### Example setup commands (run locally by a deployment operator)

~~~bash
# Generate a URL-safe callback secret locally; do not paste it into chat.
openssl rand -base64 36 | tr '+/' '-_' | tr -d '=\n'

# Store the Syncfy sandbox key as a Cloudflare Worker secret.
wrangler secret put BANK_FEED_SYNCFY_API_KEY --env staging

# Store the full HTTPS callback URL (including the random final path segment) as a Worker secret.
wrangler secret put BANK_FEED_SYNCFY_WEBHOOK_URL --env staging

# Set the mode through the protected Worker environment variable configuration.
# BANK_FEED_SYNCFY_MODE=sandbox
~~~

The callback URL must use the deployed staging Worker's HTTPS host, for example:
https://{staging-worker-host}/api/v1/integrations/syncfy/webhook/{random-path-secret}

Do not use a production bank login for sandbox validation. Syncfy API key acquisition, sandbox entitlement, production pricing, institution coverage for the specific business account and contractual authorization are provider-side prerequisites.

## Remaining live-acceptance gates

The repository now contains the native Syncfy widget/connection flow, server API adapter, tenant-bound event inbox, scheduled sync worker, transaction normalization and database controls. It cannot be verified against live banking rails until a real Syncfy sandbox API key and webhook callback URL are installed in the protected staging Worker environment. After that, run a full BBVA Empresas or Banorte Empresas sandbox/pilot journey, including initial sync, at least one subsequent refresh event, duplicate webhook delivery, two-factor reauthentication, revocation, and exact movement-count comparison with a source statement.

CSV remains the controlled fallback for institutions outside the authorized provider coverage or for a historical period that Syncfy cannot backfill. A successful provider sync never creates or posts journal entries.
