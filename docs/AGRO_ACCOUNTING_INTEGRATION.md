# Integración NODALTRA Agro → Accountant OS

## Purpose and boundary

This integration transfers selected, structured financial events from an Agro tenant into one Accountant organization and one active legal entity. It does not connect the PostgreSQL databases, reuse browser sessions, upload source files, infer tax treatment, create journal entries, approve transactions, release payments or file returns.

Accountant OS is the receiving financial system of record. Each inbound event is stored in `integrations.inbox_events` for replay protection, then as an `operations.economic_events` record and a linked `operations.transactions` record with `status='draft'`. A professional must review, classify, validate, approve and post it through the existing controlled workflow.

## Tenant mapping and credentials

An organization owner or administrator creates a connection through:

`POST /api/v1/orgs/{orgId}/integrations/nodaltra-agro`

Request:

```json
{
  "sourceTenantId": "UUID-from-the-Agro-workspace",
  "legalEntityId": "UUID-of-an-active-Accountant-legal-entity"
}
```

The organization ID in the route is only a requested scope; OIDC membership, `integration.manage`, legal-entity ownership and active status are checked in the same PostgreSQL transaction. One Agro tenant UUID can be mapped to only one Accountant organization. Creating the connection returns a random 256-bit bearer token exactly once. The database stores only its SHA-256 hash. The matching Agro server verifies the token with `GET /api/v1/integrations/nodaltra-agro/status?sourceTenantId=...` before saving it, and checks that the returned organization and legal entity equal the operator's selected IDs.

Copy the returned token into the matching Agro tenant's connector configuration immediately. Rotating the connection issues a new token and invalidates the previous one. Use the list and revoke routes without exposing credential material:

- `GET /api/v1/orgs/{orgId}/integrations/nodaltra-agro`
- `POST /api/v1/orgs/{orgId}/integrations/nodaltra-agro/revoke` with `{"sourceTenantId":"..."}`

Do not put the token in a browser URL, issue, log, source file, or chat.

## Inbound event contract

Agro sends each event to:

`POST /api/v1/integrations/nodaltra-agro/events`

Headers:

- `Authorization: Bearer <per-tenant-token>`
- `Content-Type: application/json`
- `X-Request-Id: <UUID>` (optional trace ID)

The payload has `sourceTenantId`, stable `externalEventId`, `eventType`, `occurredAt`, `description`, an MXN `transaction` snapshot (`date`, `currencyCode`, `amountMxn`) and bounded `metadata`.

Supported event types:

| Agro event | Accountant transaction draft |
|---|---|
| `agro.input_purchase` | `purchase` |
| `agro.loss_recorded` | `inventory_loss` |
| `agro.marketplace_settlement_issued` | `sale` |
| `agro.marketplace_payment_confirmed` | `purchase` (buyer-side payment record; accountant reviews the correct liability/cash treatment) |

Only the four whitelisted events are accepted in this first connector. Values must be positive, denominated in MXN, have a valid transaction date and contain no more than six decimal places. A missing amount is not converted to zero; Agro must not export an event without a verified amount.

The unique key is (Accountant organization, provider, external event ID). Replaying the same ID and same normalized payload returns the existing record IDs. Reusing the ID with a different payload returns HTTP 409. Credentials that are revoked, invalid or mapped to another source tenant fail closed.

## Data handling and security

- Per-tenant credentials are hashed; raw bearer tokens are not persisted.
- The integration mapping is protected by organization-scoped RLS. Credential lookup happens only inside a fixed-search-path SECURITY DEFINER ingestion function.
- The source tenant UUID must match the credential mapping.
- Payload and metadata size are bounded; URLs and binary files are not fetched or stored.
- The inbox, economic event, draft transaction, audit event and security event are recorded in one PostgreSQL transaction.
- The database-level integration test verifies mapping, idempotency, payload-conflict rejection, revocation and the absence of auto-created journal entries.
- The event response declares `accountingStatus: "draft"` and `autoPosted: false`.

## Release sequence

1. Apply migration `0010_nodaltra_agro_event_ingestion.sql` to the dedicated Accountant database.
2. Deploy the Accountant Worker containing the ingestion route.
3. In an Accountant organization, map the Agro tenant UUID to its active legal entity and copy the one-time token.
4. Configure the matching Agro tenant with the Accountant API URL, organization/legal-entity mapping and token; the Agro implementation encrypts the token at rest using an environment-managed 32-byte key.
5. Trigger a small test sync and verify the inbox event and draft transaction in the intended Accountant organization.
6. Verify that a replay is idempotent and that a revoked token is rejected before enabling the connector for routine operation.

The current Worker and database CI validates the code-level integration. A successful production connection still requires the actual Accountant database/Worker, the actual Agro runtime and a controlled end-to-end test with a mapped legal entity.
