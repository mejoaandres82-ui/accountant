# Accountant OS — portal foundation

Browser portal for the document operations workflow.

## Implemented

- Provider-neutral OIDC Authorization Code + PKCE using `oidc-client-ts`.
- Browser session state is stored in `sessionStorage`; no client secret is required or included.
- Organization membership and legal-entity discovery through the existing API.
- Document workbench listing with status/type/entity filters and cursor pagination.
- Document metadata drawer; no document bytes, storage keys or credentials are exposed.
- Register private HTTPS references to files held by the client in Google Drive, OneDrive, SharePoint, Dropbox or Box.
- The browser sends only the link and metadata; the API never downloads or stores file bytes.
- Explicit `pending_review` state; no UI action can accept, reject, post, file taxes or release payments.

## Local development

```powershell
cd apps/portal
Copy-Item .env.example .env.local
# Edit .env.local with the real API origin and OIDC public-client settings.
npm install
npm run typecheck
npm run build
npm run dev
```

Open the Vite URL. The identity provider must register the exact redirect URI in `VITE_OIDC_REDIRECT_URI` and the post-logout URI. Configure an SPA/public client using Authorization Code + PKCE; never add a client secret to the browser.

## Provider and API prerequisites

The portal intentionally does not invent an identity provider or API audience. Before login works, provision a real OIDC provider and configure:

- issuer / authority URL;
- public SPA client ID;
- callback and logout URIs;
- scopes and, if required by the provider, audience/resource parameter;
- an access-token audience matching the Worker `OIDC_AUDIENCE`;
- Worker JWKS URL and issuer matching the provider;
- the claim `sub` mapped to an active `identity.users.auth_subject`;
- active membership in an organization;
- exact portal origin in API `CORS_ORIGINS`.

The API currently lists memberships and legal entities; it does not yet provide an organization registration/provisioning endpoint. A user without an active membership will see an explicit message.

## Security boundaries

- Access token is kept in browser session storage and is sent only as a bearer token to the configured API origin.
- API calls use `credentials: omit`, `cache: no-store`, and no cookie-based API authentication.
- The UI does not transfer file bytes or expose storage credentials. The external source URL is shown only to authorized organization members.
- Documents remain quarantined. The API does not inspect or scan customer-managed files. Their access controls and malware checks remain the responsibility of the customer’s file provider.
- The portal does not expose accounting posting, tax filing, payroll, payments or irreversible operations.
- Never use real client records until the production launch gates in `docs/PRODUCTION_LAUNCH.md` are closed.

## Build checks

```bash
npm install --no-audit --no-fund
npm run typecheck
npm run build
```
