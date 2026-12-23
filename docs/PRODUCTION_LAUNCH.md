# Production launch readiness — NODALTRA Accounting OS

**Repository:** `mejoaandres82-ui/accountant`  
**API:** `apps/api` → Cloudflare Worker `nodaltra-accounting-api`  
**Portal:** `apps/portal` → static HTTPS hosting  
**Current release class:** no-object-storage customer-managed document references; not a complete accounting product.

Staging deployment is documented separately in [STAGING_SETUP.md](STAGING_SETUP.md). It uses its own synthetic-data database, Hyperdrive, API Worker and portal Worker; it must never reuse the shared NODALTRA database.

## 1. Active storage decision

**Cloudflare R2 is intentionally outside the active scope and is not a launch prerequisite.** The company will not provision a bucket, bind R2, or incur object-storage charges until revenue or a dedicated budget justifies it.

The current document workflow:
- Customer keeps the original file in its own Google Drive, OneDrive, SharePoint, Dropbox or Box.
- Accountant OS stores a tenant-scoped reference URL and metadata only.
- The API never fetches, downloads, proxies, scans, previews or copies the original file.
- The accountant opens the external provider and confirms that access is restricted to authorized people.
- Reference status begins as `pending_review`.
- The old binary upload endpoint responds with `410 BINARY_UPLOAD_DISABLED`.

A customer-managed link can itself grant access. Do not use public “anyone with the link” sharing. Share with named users or a controlled group, use least privilege, and treat the stored URL as sensitive. Access revocation must be done in the customer's file provider.

This mode avoids a separate object-storage bill. It does **not** remove the need for a database for tenants, permissions, references and audit.

## 2. What is implemented

- OIDC/JWKS authentication and server-side organization membership/permission checks.
- PostgreSQL migrations M27, M28, security foundation, 0007 for customer-managed references and 0008 for one-link client onboarding.
- Reference registration with HTTPS/provider allowlist, tenant validation, legal-entity check, idempotency, audit and outbox.
- Permission-aware document workbench listing and detail, including external references.
- Tenant RLS for external reference records.
- PostgreSQL 17 migration, schema, RLS, tenant-isolation, permission and append-only audit tests.
- API TypeScript/unit tests and portal TypeScript/build workflow.
- Portal with OIDC/PKCE, organization/entity selection, document references, filters/pagination, one-time client invitations, a seven-item checklist, task-linked submissions and staff acceptance/correction actions.
- Manual Cloudflare Worker deployment with dedicated Hyperdrive/database and OIDC/CORS preflight; no R2 check or binding.

Client onboarding is limited to the initial document-intake checklist. The API does not implement all 28 accounting modules, journal posting, tax calculation/submission, payroll or bank integrations.

## 3. Deployment requirements (still required)

### GitHub Environment secrets

| Secret | Purpose |
|---|---|
| `CLOUDFLARE_API_TOKEN` | Scoped token for Worker deployment and Hyperdrive reads |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare account identifier |
| `ACCOUNTING_DATABASE_URL` | Direct TLS Postgres URL for checksummed migrations |

Never commit these values or paste them into GitHub issues.

### GitHub Environment variables

| Variable | Required value |
|---|---|
| `ACCOUNTING_HYPERDRIVE_ID` | ID of dedicated Hyperdrive named `nodaltra-accounting-postgres` |
| `OIDC_ISSUER` | Real HTTPS identity-provider issuer |
| `OIDC_AUDIENCE` | Exact access-token audience |
| `OIDC_JWKS_URL` | HTTPS JWKS endpoint |
| `CORS_ORIGINS` | Exact HTTPS portal origins; wildcard rejected |
| `WORKER_BASE_URL` | Exact HTTPS API Worker origin |

### Required infrastructure

1. Provision a separate PostgreSQL database for Accounting OS. Do not reuse another product's database or the shared `nodaltra-postgres` configuration.
2. Create a dedicated login role named `nodaltra_accounting_login` with `LOGIN INHERIT`, `NOSUPERUSER`, `NOCREATEDB`, `NOCREATEROLE`, `NOREPLICATION` and `NOBYPASSRLS`. Never make `nodaltra_api_runtime` a login role; migrations create it as `NOLOGIN`.
3. Create dedicated Hyperdrive named `nodaltra-accounting-postgres` with TLS enabled and origin user `nodaltra_accounting_login`. The production workflow grants that login membership in `nodaltra_api_runtime` after migrations.
4. Verify the direct migration URL resolves to the same database host/port/name as Hyperdrive; the migration URL uses an administrative migration identity, Hyperdrive uses the least-privilege application login.
5. Configure a real OIDC provider and register the portal as a public SPA client using Authorization Code + PKCE.
6. Deploy the portal static build to an HTTPS origin and add that exact origin to API CORS.
7. Configure the GitHub Environment `production` and protected secrets/variables.
8. Provision the first organization, legal entity and initial staff identities through a controlled administrative procedure; client membership is then created by the one-time invitation workflow.

**No R2 bucket, R2 binding, R2 token permission or R2 spend is needed for this release mode.**

## 4. What the deployment workflow does

1. Validates Cloudflare access and the dedicated Hyperdrive configuration.
2. Confirms the migration URL matches the Hyperdrive origin/database and requires TLS.
3. Validates OIDC issuer/JWKS and exact HTTPS CORS origins.
4. Renders the Wrangler configuration without printing secrets.
5. Runs API typecheck and tests, then Wrangler dry-run.
6. Applies ordered migrations to a new dedicated empty database with SHA-256 migration checksums.
7. Deploys the Worker and checks `/health/live` and `/health/ready`.

The migration step refuses to bootstrap a non-empty, untracked database or modify checksums of already-applied migrations.

## 5. File reference security boundaries

- Supported hosts are limited to Google Drive, OneDrive, SharePoint, Dropbox and Box.
- Only HTTPS URLs are accepted; credentials embedded in the URL, custom ports and fragments are rejected.
- The API does not make outbound HTTP requests to the link. This avoids SSRF and avoids copying data from the customer's provider.
- Full source URLs are returned only from the authorized detail endpoint, not the list response, audit events, outbox or analytics.
- Links may contain provider-issued share tokens. Treat them as sensitive credentials.
- The customer must restrict access to named users/groups. Accountant OS does not verify provider ACLs or guarantee the file remains available.
- The external file is not malware-scanned or content-validated by Accountant OS.

## 6. Hard launch gates that remain open

- [ ] Import and verify the original 80 v4 + 26 Trust & Integrity files in GitHub; source ZIP hashes already validated locally, not yet committed/verified from a clean checkout.
- [ ] Reconcile the original 98-path / 105-operation OpenAPI contract and canonical module/task/control catalogs.
- [ ] Provision dedicated PostgreSQL and Hyperdrive.
- [ ] Configure real OIDC claims, token audience, `email`, `email_verified=true`, membership provisioning and secret rotation.
- [ ] Deploy API and portal to controlled staging; run staff login → invite client → client sign-in with matching verified email → entity-scoped checklist → linked document reference → staff review/correction → audit.
- [ ] Validate cross-tenant and role-negative tests, including that external URLs never appear in list/audit/outbox payloads.
- [ ] Complete backup/restore drill, security review, incident runbooks and monitoring.
- [ ] Review privacy notices, processor/third-party data flow, link retention and deletion with counsel.
- [ ] Complete accounting golden tests and professional accounting review before offering accounting/tax automation.

Future R2 or another object-storage provider is a separate business decision requiring an approved budget, a documented storage adapter, malware scanning, retention/deletion policy and a new release gate. It is not part of the current product path.

**Release rule:** a green CI run validates the tested code paths only. It does not certify accounting correctness, tax compliance, security posture or production readiness.

## 7. One-link client intake workflow

Migration `0008_client_invitation_and_intake_automation.sql` adds a tenant-scoped one-time invitation, client membership and document-request checklist.

- Accountant creates an invitation for one exact email address and one legal entity.
- API generates a cryptographically random 256-bit token, stores only its SHA-256 hash and returns the raw token once. It expires after seven days and can be redeemed once.
- Client must authenticate through OIDC with the exact invited email and `email_verified=true`; the redemption function assigns the least-privilege `client_portal` role with explicit legal-entity scopes.
- Seven starter requirements are created automatically. Each client submission must be tied to an open task, match its legal entity and expected document type, and use a supported customer-managed HTTPS link.
- The accountant reviews each submitted task and accepts it or asks for a correction with a written reason. Events are written to audit and outbox.
- The UI provides copy-link and WhatsApp share actions. **No outbound email or WhatsApp Business sender is configured.** The scheduled in-app due-date and review notification engine is documented in section 8; the outbox is not an external message delivery receipt.
- The workflow confirms checklist receipt/review only. It does not inspect file content, validate CFDI/SAT data, run OCR, confirm provider ACLs, post journals or file taxes.

Treat the invitation URL as a one-time credential. Share it only with the invited email address. Do not place it in public tickets, group chats or shared channels. The API stores only the token hash, but the URL in the accountant's browser and messaging history remains sensitive.

## 8. In-app due-date and review escalation engine

Migration `0009_client_notification_escalation_engine.sql` adds a recipient-scoped notification inbox and an idempotent scheduled dispatcher. The API Worker is configured with a Cron Trigger (`*/15 * * * *`). The scheduled handler calls `platform.dispatch_due_client_notifications(250)` through the dedicated Hyperdrive binding.

- Client reminders: due within 24 hours, deadline reached, and overdue at 1, 3 and 7 days.
- Staff escalations: same-day due, overdue at 1, 3 and 7 days.
- Review queue: submissions awaiting staff review at 1, 3 and 7 days.
- Notifications are persisted per recipient with a deduplication key; a repeated cron run does not duplicate a reminder.
- The dispatcher runs as `nodaltra_worker_runtime`, a non-login, non-superuser role with `NOBYPASSRLS`. A narrow RLS policy permits that role to read only the task/membership data needed by the definer function. API users can read their own notifications and update only `read_at`.
- Portal inbox refreshes on organization load and once per minute while the tab is visible.
- No email, SMS or WhatsApp Business adapter is configured. Do not describe an in-app notice as an external message or delivery receipt.

Staging acceptance: create a synthetic overdue task and a synthetic submission waiting for review; run the scheduled dispatcher twice; verify 1/3/7-day reminder rows exist once per recipient; verify client cannot see staff rows and staff cannot see client rows; verify read-state updates only affect the current user. Confirm the Cron Trigger is active after deploy. See [NOTIFICATION_ENGINE_OPERATING_MODEL.md](NOTIFICATION_ENGINE_OPERATING_MODEL.md).
