# Automatic bank feeds — provider integration contract

## Purpose

Accountant OS can accept bank movements without recurring CSV uploads. A customer authorizes a supported banking-data provider once; the provider (or a provider-specific bridge) sends normalized transaction events to the Accountant API. The API persists movements, deduplicates retries, proposes only exact one-to-one reconciliations, and keeps exceptions in the accountant review queue.

This is a push-ingestion boundary. It does not pretend that every bank or provider supports the same webhook format.

## What is implemented in this repository

- Tenant-scoped bank-data connection records with consent reference, authorized scopes, expiry and revocation state.
- No bank username/password, provider API key, access token or refresh token columns.
- Signed webhook receiver using HMAC-SHA256, a five-minute timestamp window and replay protection.
- Provider-neutral event contract so each approved provider needs only a small translation adapter.
- Event-level idempotency by provider + provider event ID.
- Transaction-level idempotency by SHA-256(provider + connection reference + provider transaction ID).
- Automatic batch and movement persistence without storing the original statement file.
- Automatic reconciliation proposals only for a unique exact match on reference, currency and signed amount against an already-posted journal line.
- All non-exact, ambiguous, duplicate, unmapped or unmatched rows remain for human review.
- RLS on connection and webhook event tables; the webhook insert path is encapsulated in a restricted SECURITY DEFINER database function.
- No journal posting, no payment initiation and no R2 dependency.

## API

### 1. Register a completed customer authorization

After a provider's hosted authorization/Connect flow succeeds, the authenticated portal integration calls:

**POST /api/v1/orgs/{orgId}/treasury/bank-feed-connections**

Example body:

~~~json
{
  "legalEntityId": "00000000-0000-4000-8000-000000000001",
  "bankAccountId": "00000000-0000-4000-8000-000000000002",
  "providerCode": "provider_slug",
  "providerConnectionRef": "opaque-provider-link-id",
  "providerAccountRef": "opaque-provider-account-id",
  "consentReference": "provider-consent-or-authorization-id",
  "consentScopes": ["accounts", "transactions"],
  "consentGrantedAt": "2026-12-23T12:00:00Z",
  "consentExpiresAt": "2027-03-23T12:00:00Z"
}
~~~

The linked Accountant bank account must already be verified. The API stores opaque provider references and the consent record, never the customer’s bank login. providerCode must be present in the protected Worker variable BANK_FEED_ALLOWED_PROVIDERS; no provider is enabled by default.

List connection status with:

**GET /api/v1/orgs/{orgId}/treasury/bank-feed-connections?legalEntityId={legalEntityId}**

A customer can immediately block local ingestion with:

**POST /api/v1/orgs/{orgId}/treasury/bank-feed-connections/{connectionId}/revoke**

This records an audit event and blocks all subsequent webhooks for that connection. The selected provider adapter must also call the provider's own revocation API; until that adapter is installed, local revocation does not by itself terminate the provider-side authorization.

### 2. Deliver normalized movements

Provider webhook or the provider-specific bridge sends:

**POST /api/v1/integrations/bank-feeds/{providerCode}/events**

Headers:

- Content-Type: application/json
- X-Bank-Feed-Signature: t={unix_seconds},v1={hex_hmac_sha256}

The signature is HMAC-SHA256 over the exact bytes of {timestamp}.{raw_request_body}, using the Worker secret BANK_FEED_WEBHOOK_SECRET. Timestamps outside ±300 seconds are rejected.

Canonical event example:

~~~json
{
  "eventId": "evt_123456",
  "eventType": "transactions.updated",
  "connectionRef": "opaque-provider-link-id",
  "accountRef": "opaque-provider-account-id",
  "periodStart": "2026-12-01",
  "periodEnd": "2026-12-02",
  "currencyCode": "MXN",
  "openingBalance": "1000.00",
  "closingBalance": "925.00",
  "transactions": [
    {
      "providerTransactionId": "tx_123",
      "bookingDate": "2026-12-01",
      "valueDate": "2026-12-01",
      "amount": "-100.00",
      "description": "Compra de insumos",
      "reference": "OP-100"
    },
    {
      "providerTransactionId": "tx_124",
      "bookingDate": "2026-12-02",
      "valueDate": null,
      "amount": "25.00",
      "description": "Reembolso",
      "reference": "OP-101"
    }
  ]
}
~~~

Amount is a decimal string in the bank account's perspective: debits negative, credits positive. Floating-point JSON numbers are rejected. If balances are supplied, both must be present and opening balance + signed movement total must equal closing balance exactly in the currency's minor units. Provider dates must be ISO calendar dates and every booking date must be inside the declared period.

## Provider adapter contract

A provider-specific adapter must:

1. Initiate the provider's hosted authorization flow; never collect or relay a customer's bank password through Accountant OS.
2. Obtain and validate the provider consent/authorization record and the scopes accounts + transactions.
3. Map the provider link/account identifiers to the opaque references stored above.
4. Verify the provider's native webhook signature, or authenticate the provider callback at the bridge boundary.
5. If the provider webhook is only a notification, fetch the changed transactions through the provider API server-to-server and translate them to the canonical event contract.
6. Sign the canonical body with the configured Accountant webhook secret and deliver it. Retries are safe because both event and transaction IDs are idempotent.
7. Revoke provider-side access when the customer revokes consent, then mark the local connection as revoked.

An adapter must document bank/institution coverage, consent screens, refresh cadence, pagination/backfill behavior, reauthentication and webhook retry semantics before being allowlisted.

## Provider selection and launch gate

The first integration candidate for a Mexican accounting pilot is **Syncfy Open Data**, subject to sandbox testing and commercial/legal approval. Its current public product page describes read-only retail and business account transactions in JSON, including descriptions, amounts, dates, references, currency, SPEI tracking and balances. Its Mexico coverage page currently lists banks including BBVA México, Banorte, Santander, Banamex, HSBC, Scotiabank, BanBajío, Banregio, Inbursa, Afirme, Banco Azteca, BanCoppel, STP and others. This is stronger public evidence for a Mexico pilot than a generic LATAM claim; exact business-account availability and transaction permissions must still be confirmed with Syncfy.

**Finerio Connect** remains a second candidate. Its current site markets consent-based bank aggregation and data categorization across Mexico and other LATAM markets. Exact institutions, business-account support, refresh semantics, consent lifecycle, webhook/polling endpoints, price and permitted accounting use must be confirmed in its current technical/commercial package.

Do not configure **Belvo** as a Mexican bank transaction feed based on its general LATAM positioning: its current API documentation lists banking information for Brazil, while Mexico offerings listed are employment/fiscal information and payments.

**Prometeo** markets bank account aggregation and account information, but its currently published MSA includes restrictions on use of data services for validation of payee/beneficiary bank account details. It should not be selected for recurring accounting ingestion unless a signed Order Form and written terms expressly authorize transaction aggregation and reconciliation for the intended use.

References:
- Syncfy Open Data: https://syncfy.com/es/products/opendata/
- Syncfy Mexico institution coverage: https://syncfy.com/es/coverage/
- Finerio Connect bank aggregation: https://www.finerioconnect.com/products/bank-aggregation
- Belvo available data in API docs: https://developers.belvo.com/apis/belvoopenapispec
- Prometeo current MSA: https://prometeoapi.com/en/legal/msa

No provider is enabled in this repository by default. Production readiness requires: signed data-processing/usage terms, confirmed Mexican institution and business-account coverage for the actual pilot bank, provider sandbox credentials, successful consent and revocation tests, native webhook or polling integration, retry/backfill tests and a complete staging reconciliation run.

## Deployment configuration

After provider approval, configure the following in the protected Cloudflare Worker environment (never commit values):

- Variable BANK_FEED_ALLOWED_PROVIDERS: comma-separated approved provider slugs.
- Secret BANK_FEED_WEBHOOK_SECRET: at least 32 random bytes, used to authenticate the canonical bridge webhook.

The API endpoint remains unavailable for writes until both are configured. The provider's own API key/secret belongs in the provider-specific adapter's protected runtime secret configuration, not in PostgreSQL or the portal.

## Operational limits

The current implementation includes the secure connection record and automatic push-ingestion API. It does **not** yet include a vendor Connect Widget/authorization initiation adapter, a provider-native polling client, or a provider-native webhook translator. Those must be implemented only after the selected provider's current technical documentation and usage rights are confirmed. Until then, the existing CSV intake remains a fallback. A successful webhook creates bank transactions and review proposals only; it never creates or posts journal entries.
