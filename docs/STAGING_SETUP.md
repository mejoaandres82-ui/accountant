# Accountant OS — isolated staging setup

## Purpose and release boundary

This guide provisions a separate Accountant staging stack. It must not reuse either existing NODALTRA database, the shared nodaltra-postgres Hyperdrive, the existing nodaltra-api Worker, or Koffein assets.

Use synthetic test identities and synthetic accounting data only. Do not place customer tax records, bank statements, payroll data, identity documents, or live customer URLs in this environment. A free-tier staging database is for integration validation, not a production data store or a production availability guarantee.

Cloudflare Workers Static Assets serves the Vite portal as a single-page application; the API and portal are separate Workers. No R2 bucket or object-storage binding is needed.

## 1. Create isolated PostgreSQL

Create a NEW Neon project named nodaltra-accounting-staging in a region close to the expected test users. Do not select an existing Supabase project or any shared NODALTRA database.

Use Neon's direct/unpooled PostgreSQL connection string for the Hyperdrive origin. Do not use Neon's pooled hostname: Hyperdrive provides the connection pooling layer. Keep the direct migration connection URL separately as a GitHub Environment secret.

The Neon Free plan is appropriate only for low-volume synthetic staging. Published limits include 1 GB storage and 100 CU-hours per project per month; the compute scales to zero after inactivity. Verify current limits in Neon before relying on them.

## 2. Create the Hyperdrive login safely

After the first migration creates nodaltra_api_runtime, the staging workflow grants its permissions to a separate login role. Create that login role in the Neon SQL Editor using a unique generated password. Do not paste the password into chat, commit it, or put it in a GitHub variable.

~~~sql
CREATE ROLE nodaltra_accounting_login
  WITH LOGIN INHERIT
  PASSWORD '<GENERATE_AND_INSERT_A_UNIQUE_PASSWORD>'
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
~~~

This role is only the connection identity used by Hyperdrive. It must not be a superuser, database owner, or migration administrator. The API permission role nodaltra_api_runtime remains NOLOGIN; do not change it to LOGIN.

Create a Hyperdrive configuration in the same Cloudflare account:

- Name: nodaltra-accounting-staging-postgres
- Origin: the new Neon project's direct/unpooled host, port 5432, database name, and the login nodaltra_accounting_login.
- TLS: required / verify-full where supported.
- Password: the unique password generated for that login.
- Hyperdrive config ID: keep it for the GitHub environment variable.

The direct migration URL and Hyperdrive must point to the same host, port, and database. The preflight checks these values and rejects a different Hyperdrive name or connection user.

## 3. Configure the staging GitHub Environment

In the repository settings, create a GitHub Environment named staging.

**Secrets**

| Name | Value |
|---|---|
| CLOUDFLARE_API_TOKEN | Cloudflare token scoped to read Hyperdrive configurations and edit/deploy Workers. |
| CLOUDFLARE_ACCOUNT_ID | The target Cloudflare account ID. |
| ACCOUNTING_DATABASE_URL | Direct TLS PostgreSQL URL for migrations and schema assertions. Use the database administrator/migration identity, not the Hyperdrive login. Add sslmode=require or stricter. |

**Variables**

| Name | Required value |
|---|---|
| ACCOUNTING_HYPERDRIVE_ID | ID of nodaltra-accounting-staging-postgres. |
| OIDC_ISSUER | Exact HTTPS issuer used by the identity provider. |
| OIDC_AUDIENCE | Exact audience expected in API access tokens. |
| OIDC_JWKS_URL | HTTPS JWKS endpoint. |
| CORS_ORIGINS | https://nodaltra-accounting-portal-staging.koffein.workers.dev |
| WORKER_BASE_URL | https://nodaltra-accounting-api-staging.koffein.workers.dev |
| PORTAL_BASE_URL | https://nodaltra-accounting-portal-staging.koffein.workers.dev |
| VITE_OIDC_CLIENT_ID | Public SPA client identifier from the identity provider. |
| VITE_OIDC_REDIRECT_URI | https://nodaltra-accounting-portal-staging.koffein.workers.dev/auth/callback |
| VITE_OIDC_POST_LOGOUT_REDIRECT_URI | https://nodaltra-accounting-portal-staging.koffein.workers.dev |
| VITE_OIDC_SCOPE | Optional; defaults to openid profile email. |
| VITE_OIDC_RESOURCE | Optional provider-specific resource parameter; leave empty unless required. |

The Cloudflare account's current workers.dev subdomain is koffein; the workflow uses the separate Worker names above. If you later attach a custom domain, update the portal/API origins, CORS and OIDC callback together.

## 4. Configure OIDC

Register a public Single Page Application client with Authorization Code + PKCE (no client secret in the browser). Allow the exact redirect URI and post-logout URI above.

The API validates access tokens against the issuer, JWKS and audience. Its tenant invitation flow also requires the access-token claims sub, email and email_verified=true; ensure the identity provider includes the email claims in the API access token, not only in the ID token or UserInfo response. The client portal uses the same issuer and public client ID.

## 5. Deploy staging

After the Neon project, database role, Hyperdrive, OIDC client and GitHub Environment are configured:

1. Open GitHub Actions in mejoaandres82-ui/accountant.
2. Select Deploy Accountant staging.
3. Run the workflow with confirm_staging=true.

The workflow checks the independent database and Hyperdrive origin, verifies the least-privilege database login, checks OIDC/CORS settings, typechecks and tests the API, applies checksummed migrations, verifies schema/RLS assertions, deploys the API, verifies readiness, builds and deploys the portal, then probes the portal root and callback route.

Expected staging origins:

- API: https://nodaltra-accounting-api-staging.koffein.workers.dev
- Portal: https://nodaltra-accounting-portal-staging.koffein.workers.dev

## 6. Staging acceptance

Before any customer demonstration, validate with synthetic users and records:

- Staff OIDC login and initial organization/legal-entity provisioning.
- One-time invitation to a synthetic client with an exact matching, verified email.
- Client sees only the invited legal entity and its seven starter tasks.
- Submit a customer-managed test link; confirm the API records only the HTTPS reference and metadata, not file bytes.
- Staff accepts the reference or requests a correction; verify audit events.
- Run notification dispatch twice; verify idempotency and recipient isolation.
- Verify cross-tenant and role-negative RLS tests.
- Confirm /health/live, /health/ready, portal root and /auth/callback return successfully.
- Confirm Cron Trigger is active after deploy and that in-app notifications appear in the portal.

The staging workflow does not certify the 28 accounting modules, accounting or tax correctness, SAT compliance, electronic filing, payroll, bank integrations, or production readiness.

## 7. Production is a separate gate

Do not reuse this free staging database for real client data. Production requires its own dedicated PostgreSQL project/service, an independent Hyperdrive, backup and restore tests, monitoring/incident response, access and retention policies, legal/privacy review, and professional accounting validation. The production workflow remains separately gated by the production GitHub Environment and a manual confirmation.

R2 remains out of scope. No file bytes are copied or stored by this release path.
