# Update Control Tower — UI specification

## Goal

Give platform administrators, accountants, legal/regulatory professionals, payroll specialists, security engineers and tenant administrators one control room for ecosystem updates. The UI must not imply that a detected change is already legally effective or production-approved.

## Main layout

### 1. Global status header
- Sources fresh / aging / stale / unavailable / not covered.
- Critical updates awaiting review.
- Packages blocked by failed tests.
- Approved changes scheduled by effective date.
- Production releases under canary.
- Open rollbacks/security advisories.

### 2. Scope selector
Filters: organization, legal entity, state, municipality, industry, tax regime, employee/workforce profile, accounting framework, active modules, vendor/provider, environment and date range. The default view is limited to the user's authorized entity scope.

### 3. Source registry table
Columns: authority, source title, tier, category, scope, canonical URL, retrieval method, license, polling cadence, last successful fetch, last changed, freshness, parser version, owner, error count. Actions: inspect, verify source, pause, resume, change cadence (permissioned), create manual review.

### 4. Change inbox
Filters: anticipated/draft, published, effective, repealed, vendor release, CVE, API deprecation, AI model change, internal policy. Each card shows exact date semantics, original source link, artifact hash, diff summary, authority tier, affected profiles and confidence. AI-generated summaries are explicitly labeled and never presented as legal text.

### 5. Impact graph
Display affected modules, rule versions, parameter keys, connectors, database schemas, open/closed periods, transactions, declarations, payrolls, tenants and workflows. Show missing/unknown impact nodes; absence of impact data blocks high-risk rollout.

### 6. Update package view
Tabs: source evidence; diff; applicability; data migration; test matrix; backtest; shadow result; security/license review; approvers; release plan; rollback plan. Package manifest is immutable after approval; modifications create a new version.

### 7. Decision Workbench handoff
For human decisions show: question, evidence, source text reference, publication/effective dates, current vs proposed rule, affected entities/periods, financial/tax/payroll impact, alternatives, uncertainty, risk, required professional role, deadline and approval scope. Decision actions: approve, reject, request evidence, request legal interpretation, defer to effective date, or authorize controlled remediation. No generic “approve all” for unrelated packages.

### 8. Release manager
Stages: sandbox, staging, internal tenant, canary, cohort, production. Display package hash, tests, approval quorum, effective date, expected blast radius, rollback plan, health metrics and abort thresholds.

### 9. Freshness and coverage report
Show not only monitored sources but uncovered jurisdictions, sources unavailable, licenses missing, unverified sources and modules with stale critical parameters. Never show 100% coverage unless all declared scope dimensions are registered and monitored.

### 10. Audit timeline
Append-only timeline from source observation to activation, including hashes, parser versions, approvals, users, test runs, migrations, deployments, rollback and post-release assertions.

## UI states

- `NEW_CANDIDATE`: detected, not yet verified.
- `NEEDS_SOURCE_VERIFICATION`: source authority or license unclear.
- `ANTICIPATED_NOT_BINDING`: published as anticipatory/draft only.
- `PUBLISHED_FUTURE_EFFECTIVE`: official but not yet effective.
- `IMPACT_REVIEW`: scope not finalized.
- `TEST_BLOCKED`: tests failed.
- `APPROVAL_REQUIRED`: qualified reviewer needed.
- `SCHEDULED`: approved, awaiting effective/deployment time.
- `CANARY`: partial rollout.
- `ACTIVE`: deployed and monitoring.
- `ROLLBACK`: rollback/compensating remediation underway.
- `STALE_SOURCE`: source SLA missed.