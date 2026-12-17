# Implementation Preflight

1. Import the complete v4 ZIP and verify its SHA-256 manifest.
2. Resolve stale documentation counts and normalize enums from the canonical CSVs.
3. Import exact migrations 0001–0005 and all module/data/event schemas.
4. Execute clean-install and upgrade migrations in PostgreSQL staging.
5. Validate RLS using runtime roles; no owner/superuser tests as proof.
6. Approve source authority, effective dates and reference datasets for the first accounting pathway.
7. Implement deterministic posting and idempotent outbox/inbox.
8. Execute unit/golden/property/integration/E2E and security tests.
9. Run a supervised pilot using authorized synthetic/limited data.
10. Enable production only after all gates and required professional approvals.

The first pathway should be participant intake → evidence → validation → missing-information workflow → economic event → approval → journal → reconciliation. It must not be declared operational until all steps execute and evidence is inspectable.
