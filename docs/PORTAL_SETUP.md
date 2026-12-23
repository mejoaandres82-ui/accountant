# Portal connection and release runbook

**Portal:** `apps/portal`  
**API:** `apps/api` → Cloudflare Worker `nodaltra-accounting-api`  
**State:** portal code and production build are merged to `main`; identity, API, database and hosting resources still need environment provisioning.

## 1. Current portal capability

Implemented and CI-verified:
- OIDC public-client login using Authorization Code + PKCE.
- Organization and legal-entity discovery for existing memberships.
- Document list with status, type and entity filters.
- Keyset pagination and metadata detail drawer.
- PDF/XML/JPEG/PNG upload up to 10 MiB to the existing API's private quarantine bucket.
- Explicit quarantine status and no automatic acceptance or accounting posting.

Not implemented:
- Self-service workspace, organization or legal-entity creation.
- Malware scan worker and acceptance/rejection review actions.
- Document download/preview.
- Journal posting, fiscal calculation/submission, payroll, bank movements or payments.
- Production hosting and live identity-provider connection.

## 2. Local portal build

Use Node.js 22.12+ (the GitHub Actions runner currently uses Node 22.24).

```powershell
cd apps/portal
Copy-Item .env.example .env.local
# Edit .env.local using the values from the configured OIDC provider and API.
npm install
npm run typecheck
npm run build
npm run dev
```

Vite outputs static assets into `apps/portal/dist`. Do not commit `.env.local`, access tokens, client secrets, private keys or customer data.

## 3. OIDC application registration

Create an OIDC **public SPA client** in the chosen identity provider:

- Grant / flow: Authorization Code.
- PKCE: required, S256.
- Client secret: none; never place a secret in Vite variables or browser code.
- Redirect URI: exactly `https://<portal-host>/auth/callback`.
- Local redirect URI for development: `http://localhost:5173/auth/callback`.
- Post-logout URI: exactly `https://<portal-host>/`.
- Local post-logout URI: `http://localhost:5173`.
- Scopes: `openid profile email` plus only scopes the provider actually supports.
- Audience: access token must have an `aud` accepted by Worker `OIDC_AUDIENCE`.
- Issuer: access-token `iss` must match Worker `OIDC_ISSUER`.
- JWKS: Worker `OIDC_JWKS_URL` must expose the signing keys for that issuer.

If the provider needs an `audience` or `resource` authorization parameter, set `VITE_OIDC_AUDIENCE` or `VITE_OIDC_RESOURCE`. Do not guess those values; use the provider's documented configuration.

The portal sends the access token to the API as a Bearer token. The Worker maps the token `sub` claim to an active `identity.users.auth_subject`, then checks active membership and permissions in PostgreSQL. An authenticated identity with no active membership cannot access organization data.

## 4. Portal environment variables

Copy `apps/portal/.env.example` to `.env.local` for local work, or configure equivalent build-time variables in the static-hosting environment:

| Variable | Required | Meaning |
|---|---|---|
| `VITE_API_BASE_URL` | Yes | HTTPS origin of the deployed Worker, no trailing slash |
| `VITE_OIDC_AUTHORITY` | Yes | OIDC issuer / authority |
| `VITE_OIDC_CLIENT_ID` | Yes | Public SPA client ID |
| `VITE_OIDC_SCOPE` | No | Defaults to `openid profile email` |
| `VITE_OIDC_AUDIENCE` | Provider-specific | Optional audience request parameter |
| `VITE_OIDC_RESOURCE` | Provider-specific | Optional resource request parameter |
| `VITE_OIDC_REDIRECT_URI` | Recommended | Exact registered callback URI |
| `VITE_OIDC_POST_LOGOUT_REDIRECT_URI` | Recommended | Exact registered logout URI |

Vite exposes `VITE_*` values in browser bundles. They must be non-secret public configuration only.

## 5. API / Cloudflare configuration

Set the exact portal origin in the Worker `CORS_ORIGINS` configuration. Do not use `*`. For local development, allow only `http://localhost:5173` in a separate development Worker configuration.

The existing production deploy workflow still requires:
- Cloudflare API token and account ID as GitHub Environment secrets.
- Dedicated empty PostgreSQL database and dedicated Hyperdrive.
- R2 enabled and private bucket `nodaltra-accounting-documents`.
- Worker OIDC issuer, audience and JWKS.
- Exact HTTPS `CORS_ORIGINS` and `WORKER_BASE_URL`.
- Protected GitHub Environment named `production`.

The portal must not be deployed to a public hostname until the API is deployed to a controlled environment and CORS/issuer/audience values match.

## 6. First user and organization provisioning

The API exposes membership discovery, legal-entity discovery and document intake/metadata routes. It does not yet expose public organization creation, invitation or membership provisioning.

Before the first login:
1. Provision the organization and legal entity through an approved administrative database procedure or controlled migration.
2. Provision the OIDC subject in `identity.users.auth_subject`.
3. Create an active membership with least-privilege role/scopes.
4. Verify tenant isolation and role permission tests.
5. Only then share the portal URL with that user.

Do not use direct SQL from the browser. Do not expose database credentials to a customer or to the SPA. Add a privileged server-side provisioning flow before offering self-service onboarding.

## 7. Release gates before real customer data

- [ ] OIDC issuer, audience, JWKS and SPA redirect URIs verified against real tokens.
- [ ] Organization, legal entity, user and membership provisioning tested.
- [ ] Dedicated PostgreSQL/Hyperdrive provisioned and restore drill completed.
- [ ] R2 enabled, private bucket created and malware scanning integrated.
- [ ] Exact portal origin added to API CORS; hostile origins rejected.
- [ ] End-to-end test: login → organization → legal entity → upload → list → detail.
- [ ] Negative tests for cross-tenant access, role denial, expired token and missing membership.
- [ ] Document acceptance/rejection process reviewed and audited.
- [ ] Contract, privacy notice, retention and deletion rules reviewed.
- [ ] Staging and incident runbooks approved before production.

**Release status:** source and CI build are ready; external resource provisioning and production validation are not complete.
