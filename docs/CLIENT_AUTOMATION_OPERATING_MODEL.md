# Client operations — one-link onboarding and document intake

## Objective

Remove routine chasing between an accounting firm and its customer. A staff member starts onboarding once; the customer gets one secure entry point and a structured list; every response updates the shared work queue; the accountant reviews exceptions and confirms receipt.

This workflow is an intake and evidence-coordination layer. It is not an autonomous accountant, document scanner, tax agent or accounting posting engine.

## End-to-end pathway

| Stage | Accountant / system | Client | Result |
|---|---|---|---|
| 1. Prepare | Selects an existing legal entity and enters the customer's exact email | — | Invitation request |
| 2. Create | API validates permission and entity; creates a cryptographically random one-time token; saves only SHA-256(token); creates seven starter tasks | — | Seven-day invitation |
| 3. Share | Copies link or opens WhatsApp share sheet | Receives the link | No email sender is assumed |
| 4. Authenticate | — | Signs in through the configured OIDC provider with the same email | Verified identity |
| 5. Redeem | API verifies `email_verified=true`, exact email, token hash, status and expiry; consumes token once | Accesses client portal | Least-privilege `client_portal` membership scoped to the invited legal entity |
| 6. Fulfil | Sees shared task progress | Chooses a requested item and submits a private HTTPS link to a supported customer-managed provider | New external reference and task moves to `submitted` |
| 7. Review | Opens the customer-owned file in the provider, checks access and makes the professional intake decision | Sees current state | Task moves to `accepted` or `needs_correction` with a note |
| 8. Continue | Works only on outstanding or exception items | Supplies corrected link or missing item | Audit and outbox events preserve the trail |

## Initial checklist

The initial template contains seven generic requirements:

1. Constancia de Situación Fiscal.
2. Comprobante de domicilio fiscal.
3. Acta constitutiva y poderes vigentes (cuando aplique).
4. Estado de cuenta bancario.
5. CFDI emitidos.
6. CFDI recibidos.
7. Soporte de nómina (cuando aplique).

This is a starter template, not a universal legal/tax checklist. The accounting firm must tailor requirements to the engagement, tax regime, client size, period and professional judgment. The current template should not imply that every item applies to every client.

## Security and privacy controls

- Invitation token: 32 random bytes (256 bits), URL-safe hexadecimal representation.
- Persistence: SHA-256 hash only; raw token is returned once at creation.
- Expiry: seven days.
- Redemption: single-use and authenticated.
- Identity binding: the OIDC access token must contain the invited email and `email_verified=true`; `name` is optional.
- Tenant / entity scope: membership is created only in the invitation's organization, with `legalEntityIds` limited to the invited legal entity.
- Role: `client_portal` can submit document references and read its own checklist/documents. It does not receive invitations, task review, journal approval/posting, tax filing or payment permissions.
- Document handling: only HTTPS references from an explicit provider allowlist. Accountant OS does not download, proxy, store, scan or OCR source files.
- Audit: invitation creation, redemption, reference submission and task decision create audit/security/outbox events. Source URLs and raw invitation tokens are not copied to event payloads.
- Idempotency: document reference creation retains the existing idempotency-key guard.

## Task states

| State | Meaning | Next permitted actor/action |
|---|---|---|
| `requested` | Waiting for the client | Client submits a reference |
| `submitted` | A reference is linked to the task | Accountant/reviewer accepts or requests correction |
| `accepted` | The request is marked as fulfilled by the accountant | No further submission on this task |
| `needs_correction` | Accountant provided a correction note | Client submits a replacement reference |
| `waived` | Firm explicitly treats item as not applicable | No client submission |

The task's `accepted` status means the accountant accepted the intake request. It does not mean that Accountant OS verified the file's contents, malware status, authenticity, CFDI validity, tax treatment or accounting classification.

## Communication boundaries

The portal returns a one-time link for copying or opening WhatsApp with a prefilled message. There is no configured outbound email sender, WhatsApp Business API or SMS gateway. A Cloudflare Cron Trigger runs every 15 minutes and creates tenant-scoped in-app notices for due-soon, due-today and 1/3/7-day overdue requests, plus 1/3/7-day staff reminders for submissions waiting for review. The portal refreshes the in-app inbox every minute while visible. These are application notifications, not emails or WhatsApp messages; the outbox does not imply external delivery.

## What remains outside this automation

- Provisioning the first accounting-firm organization, legal entity and initial staff identities.
- Email/WhatsApp/SMS delivery and delivery receipts. In-app reminder schedules and 1/3/7-day escalation are implemented; outbound communication remains a separate adapter.
- OAuth integration to Drive/OneDrive, provider ACL verification, automatic folder creation and direct photo upload into customer-owned storage.
- Binary hosting, antivirus, file parsing, OCR, CFDI XML/PDF reconciliation and source-content validation.
- Tax calculations, SAT filings, payroll, bookkeeping, journal posting, payments and period close.
- Production deployment, real-provider OIDC claim validation, backups, recovery and security/privacy review.

## Acceptance criteria

- An unauthorized role cannot create invitations or review tasks.
- Invalid, expired, revoked, reused or email-mismatched invitation tokens fail closed.
- Plaintext invitation tokens are never persisted.
- A client cannot access a different organization's data or a legal entity outside its invitation scope.
- A client cannot submit a reference without selecting an assigned open task.
- Task entity and document type must match the requested checklist item.
- Only designated staff can accept a task or request a correction.
- Every invitation, submission and decision has an auditable event.
- CI applies the full migration chain to PostgreSQL 17 and checks forced RLS plus client role privileges.
- Production remains blocked until the actual staging flow has been executed with a real OIDC provider and a dedicated PostgreSQL/Hyperdrive instance.

## In-app notification engine

See [NOTIFICATION_ENGINE_OPERATING_MODEL.md](NOTIFICATION_ENGINE_OPERATING_MODEL.md) for schedule, recipient rules, idempotency, retry behavior, database role boundaries and production acceptance criteria. The engine stores notices inside the application only; it does not send external messages or expose file URLs.
