# Accountant OS — portal foundation

Browser portal for the document operations workflow.

## Implemented

- Provider-neutral OIDC Authorization Code + PKCE using `oidc-client-ts`.
- Browser session state is stored in `sessionStorage`; no client secret is required or included.
- Organization membership and legal-entity discovery through the existing API.
- Document workbench listing with status/type/entity filters and cursor pagination.
- Document metadata drawer; no document bytes, storage keys or credentials are exposed.
- Register private HTTPS references to files held by the client in Google Drive, OneDrive, SharePoint, Dropbox or Box.
- Create one-time client invitations from the accountant workspace and share the resulting link by copy/paste or WhatsApp.
- Accept an invitation only after OIDC authentication with the same verified email address; invitations expire after seven days and are single-use.
- Provision a least-privilege client membership scoped to the invited legal entity and create a seven-item starter checklist.
- Let clients register a reference against a requested checklist item; show task state and staff correction notes.
- Let authorized accountant/reviewer roles accept a submitted checklist item or request a correction.
- The browser sends only the link and metadata; the API never downloads or stores file bytes.
- Task-level receipt review is available; it is distinct from validating the underlying file or approving/posting accounting entries. No UI action posts journals, files taxes, runs payroll or releases payments.
- Invitation email/WhatsApp delivery is not automated: a staff member copies the one-time link or opens WhatsApp. The outbox records events but there is no notification delivery worker.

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
- API access token claims `email` and `email_verified: true` for invite redemption; `name` is optional;
- active membership in an organization;
- exact portal origin in API `CORS_ORIGINS`.

The API can invite client members into an existing organization and legal entity. It does not self-provision a new firm, its first legal entity or the firm's initial staff account; that first administrative setup remains controlled. A user without an active membership or valid invite sees an explicit error.

## Security boundaries

- Access token is kept in browser session storage and is sent only as a bearer token to the configured API origin.
- API calls use `credentials: omit`, `cache: no-store`, and no cookie-based API authentication.
- The UI does not transfer file bytes or expose storage credentials. The external source URL is shown only to authorized organization members.
- The intake checklist tracks submission and accountant review, but it does not inspect, scan, OCR or certify file contents. The customer’s file provider remains responsible for access controls and malware checks.
- The portal does not expose accounting posting, tax filing, payroll, payments or irreversible operations.
- Never use real client records until the production launch gates in `docs/PRODUCTION_LAUNCH.md` are closed.

## Build checks

```bash
npm install --no-audit --no-fund
npm run typecheck
npm run build
```
