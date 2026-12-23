# Portal connection and release runbook — no object storage

**Portal:** `apps/portal`  
**API:** `apps/api` → Cloudflare Worker `nodaltra-accounting-api`  
**Document mode:** customer-managed file references. Accountant OS does not store file bytes.

## 1. Current portal capability

Implemented and CI-verified:
- OIDC Authorization Code + PKCE using a public SPA client.
- Organization and legal-entity discovery for existing memberships.
- Document/reference list with status, type and entity filters.
- Keyset pagination and authorized metadata detail.
- Register private HTTPS references from Google Drive, OneDrive, SharePoint, Dropbox or Box.
- The API records reference URL and metadata only; it never fetches or stores file bytes.
- References start in `pending_review`.

Not implemented:
- Self-service workspace, organization, user or legal-entity creation.
- Reading, downloading, previewing, scanning or OCR of external files.
- Automatic provider permission checks or file-availability checks.
- Journal posting, tax calculation/submission, payroll, bank movements or payments.
- Production hosting or a live identity-provider connection.

## 2. Storage policy

**R2 is not used, provisioned or required.** Binary uploads are disabled. The portal's old `POST /documents` upload request returns `410 BINARY_UPLOAD_DISABLED`.

The customer must keep each original file in its own approved provider. Accountant OS records a link plus display name, document type and legal entity. The accountant opens the source provider in a new tab and completes their review there.

This is a workflow reference, not a file vault:
- No file bytes are sent to the Worker.
- No file bytes are persisted in Accountant OS.
- No malware scan or content validation is performed by Accountant OS.
- A stored link may itself grant access. Treat it as sensitive.
- Use links restricted to named users/groups; do not use public “anyone with link” URLs.
- Revoking access or deleting the original is done in the customer's provider. The accountant must re-check access before relying on a file.

The API only accepts HTTPS links for Google Drive, OneDrive, SharePoint, Dropbox and Box. It does not make outbound requests to those hosts.

## 3. Local portal build

Use Node.js 22.12+ (CI currently uses Node 22.24).

```powershell
cd apps/portal
Copy-Item .env.example .env.local
# Edit .env.local with the public API origin and OIDC SPA settings.
npm install
npm run typecheck
npm run build
npm run dev
```

Vite outputs static assets to `apps/portal/dist`. Never commit `.env.local`, access tokens, client secrets, private keys, customer files or share links.

## 4. OIDC application registration

Create an OIDC **public SPA client**:

- Flow: Authorization Code.
- PKCE: required, S256.
- Client secret: none. Never place a secret in the browser.
- Redirect URI: exactly `https://<portal-host>/auth/callback`.
- Post-logout URI: exactly `https://<portal-host>/`.
- Local redirect URI: `http://localhost:5173/auth/callback`.
- Local post-logout URI: `http://localhost:5173`.
- Scopes: `openid profile email` plus only supported scopes.
- Access-token audience must match Worker `OIDC_AUDIENCE`.
- Token issuer must match Worker `OIDC_ISSUER`.
- Worker `OIDC_JWKS_URL` must serve signing keys for that issuer.

The portal sends the access token to the API as a Bearer token. Worker maps `sub` to an active `identity.users.auth_subject`, then checks membership and permissions in PostgreSQL.

## 5. Portal environment variables

| Variable | Required | Meaning |
|---|---|---|
| `VITE_API_BASE_URL` | Yes | HTTPS origin of the deployed Worker, without trailing slash |
| `VITE_OIDC_AUTHORITY` | Yes | OIDC issuer / authority |
| `VITE_OIDC_CLIENT_ID` | Yes | Public SPA client ID |
| `VITE_OIDC_SCOPE` | No | Defaults to `openid profile email` |
| `VITE_OIDC_AUDIENCE` | Provider-specific | Optional audience request parameter |
| `VITE_OIDC_RESOURCE` | Provider-specific | Optional resource request parameter |
| `VITE_OIDC_REDIRECT_URI` | Recommended | Exact registered callback |
| `VITE_OIDC_POST_LOGOUT_REDIRECT_URI` | Recommended | Exact logout URI |

Vite exposes `VITE_*` values in browser bundles. Use public configuration only.

## 6. API / Cloudflare configuration without R2

The Worker requires the dedicated PostgreSQL Hyperdrive and real OIDC configuration. It does not require:
- R2 enabled;
- an R2 bucket;
- an R2 binding;
- R2 API token permissions;
- file storage spend.

Set only the exact portal HTTPS origin in `CORS_ORIGINS`; wildcard is rejected. For local development, use a separate development Worker configuration and allow only `http://localhost:5173`.

Production still requires a dedicated PostgreSQL database and Hyperdrive for multi-tenant records, references, permissions and audit. Removing R2 does not eliminate the database requirement.

## 7. First user and organization provisioning

The API exposes membership discovery, entity discovery, reference registration and document metadata routes. It does not expose public organization creation, invitation or membership provisioning.

Before login:
1. Provision the organization and legal entity through a controlled administrative procedure.
2. Provision the OIDC subject in `identity.users.auth_subject`.
3. Create an active membership with least-privilege role/scopes.
4. Verify tenant isolation and role permissions.
5. Only then share the portal URL.

Do not use direct SQL from the browser or expose database credentials to customers.

## 8. Release gates before real customer data

- [ ] Real OIDC issuer, audience, JWKS, callback and logout URI verified.
- [ ] Organization, entity, user and membership provisioning tested.
- [ ] Dedicated PostgreSQL/Hyperdrive provisioned and restore drill completed.
- [ ] Exact portal origin added to CORS; hostile origins rejected.
- [ ] End-to-end test: login → organization → entity → register reference → list → detail.
- [ ] Negative tests for cross-tenant access, role denial, expired token and missing membership.
- [ ] Provider links restricted to named users/groups and reviewed for public-sharing exposure.
- [ ] External URLs excluded from list responses, logs, audit events and outbox payloads.
- [ ] Contracts, privacy notice, link retention and deletion responsibilities reviewed.
- [ ] Staging and incident runbooks approved before production.

**Release status:** portal source and CI build are integrated; production identity, database, hosting and first-customer validation remain open.
