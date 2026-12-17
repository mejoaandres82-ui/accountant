# M27 — Continuous Update & Ecosystem Intelligence

## Purpose

Keep NODALTRA and each customer configuration current across the full declared operational scope: laws, regulations, tax schemas, accounting standards, labor and social-security parameters, economic data, state/municipal requirements, sector obligations, official administrative software, external APIs, infrastructure vendors, runtimes, dependencies, CVEs, AI providers/models, security/privacy terms and internal policies.

“Everything” means all sources relevant to an entity's registered jurisdiction, activity, tax/labor profile, accounting framework, enabled modules, vendors and technical dependencies. It does not mean indiscriminate crawling of the internet. Coverage gaps must be explicitly reported.

## Responsibilities and boundary with M26

- M27 discovers and captures changes, maintains source health, classifies candidate changes, maps impacts, stages packages, orchestrates tests/releases, monitors deployments and coordinates rollback.
- M26 owns authority/source governance and approved executable regulatory/policy rules. It controls legal interpretation, rule lifecycle and professional authorization.
- M25 Decision Workbench receives high-impact, ambiguous, material or legally reserved decisions.
- No agent can approve or activate a binding legal, tax, labor, accounting or payroll rule by itself.

## Source classes

- A1_PRIMARY_LEGAL: promulgated law, decree, resolution or official gazette instrument (e.g., DOF and state/municipal gazettes).
- A2_OFFICIAL_AUTHORITY: official regulator or public authority page, API, technical guide or administrative data (SAT, IMSS, INEGI, Banxico, CONAC, STPS, CONASAMI). Legal basis still requires the underlying instrument where applicable.
- A3_LICENSED_STANDARD: CINIF/IFRS or other standards whose text may be licensed; metadata can be tracked but full content use requires rights.
- B1_VENDOR: platform/runtime/database/model-provider release notes and contract terms.
- B2_SECURITY_ADVISORY: official CVE, vendor advisory, GitHub Advisory Database, OSV, package registries.
- C_SECONDARY_SIGNAL: professional press or secondary analysis; discovery signal only, never sole legal authority.
- I_INTERNAL_POLICY: versioned tenant or platform policy.

## Source record schema

Each source record must have: source_id, authority, title, category, authority_tier, jurisdiction, scope_tags, canonical_url, retrieval_method, polling_cadence, freshness_slo, authentication/secret reference, rate limits, terms/license, parser version, owner role, permitted storage/use, date semantics, last successful observation, health status and escalation owner.

## Update lifecycle

1. Discover: scheduled poll or event notification.
2. Capture: save original bytes/metadata when rights permit; record canonical URL, time, hash, ETag, parser version and provenance.
3. Verify: confirm authority, signature/official host, source class, license and publication state.
4. Normalize: extract structured values and dates; separate observed_at, published_at, effective_from, effective_to, announced_at, approved_at and activated_at.
5. Diff: compare versions and preserve the exact source artifact.
6. Classify: legal, accounting standard, fiscal parameter, labor/social security, economic series, API/connector, runtime/dependency, CVE, AI model/provider, privacy, sector or internal policy.
7. Scope: map legal entity/jurisdiction/activity/regime/workforce/industry/framework and dependency graph.
8. Assess: affected modules, schemas, forms, rules, parameters, periods, open workflows, past calculations, software components and tenants.
9. Build immutable package: source evidence, diff, code/config/schema changes, compatibility, data migration, test suites, approvals, activation schedule and rollback/compensation.
10. Test: unit, golden cases, regression, backtest, shadow run, integration, security, performance and tenant-isolation tests.
11. Approve: professional, legal, accounting, payroll, security, privacy and engineering approvals according to risk matrix.
12. Schedule: honor effective date, timezone, tenant period and source transitory provisions.
13. Canary: sandbox → staging → internal tenant → selected canary → gradual cohort → production.
14. Monitor: compare outputs, exception rate, failed controls, API errors, latency and financial deltas.
15. Rollback/remediate: rollback code/config when safe; for external filings/payments/posted ledger, create controlled compensating or correction workflows, never erase history.
16. Close: preserve source, tests, approvals, signatures, deployment evidence, exceptions and post-release verification.

## Temporal semantics

Never collapse these clocks: source_published_at, source_announced_at, legal_effective_from, legal_effective_to, source_observed_at, ingested_at, package_approved_at, deployment_activated_at, transaction_date, accounting_period and calculation_as_of_date. A published date is not necessarily effective date; an anticipated administrative rule is not necessarily binding.

## Update classes and approval policy

| Change class | Automation | Required approval | Production gate |
|---|---|---|---|
| Source metadata/health only | Automatic | Platform owner for source changes | Schema and allowlist tests |
| Public reference parameter (e.g., UMA, INPC, salary minimum) | Detect/parse/stage automatically | Domain owner; legal review if interpretation or scope unclear | Unit, scope, geography, effective-date and regression tests |
| Tax/legal rule logic | AI may summarize/draft only | Legal/tax professional + accounting owner + engineering | Golden cases, legal-source link, date applicability and signed release |
| NIF/IFRS/CONAC interpretation | Metadata detection; content only if licensed | Accounting standards/government-accounting specialist | License, applicability and financial-reporting regression |
| Labor/payroll rules | Detect and model future-effective change | Labor/payroll professional + legal | Worker scope, salary base, overtime, payroll and SUA/IMSS regression |
| API/connector change | Automated detection and compatibility tests | Integration owner | Sandbox contract tests, replay, canary and fallback |
| Runtime/dependency/CVE | SBOM scan and risk triage automated | Security/engineering; emergency path allowed | Unit/integration/security tests, backup and rollback |
| AI model/provider/terms | Detect and pin; run shadow tests | AI owner + privacy/security + domain owners | Accuracy, tool-call, privacy, retention, region, cost and rollback checks |
| Internal workflow/config | Draft and impact analysis automatic | Authorized tenant process owner | Policy version, permission and SoD tests |

## Freshness policy

Every source has a `freshness_slo_hours` and criticality. `fresh`, `aging`, `stale`, `unavailable`, `not_covered` states are visible. A stale source may only warn for low-risk information; if it controls a payroll/tax/financial calculation, a block or professional review is required according to policy. The system must never silently reuse a value whose validity is unknown.

Default monitoring cadences in `update_source_registry.csv` are engineering starting values, not statutory deadlines. Adjust to official feed availability, source terms, operational criticality and rate limits.

## Security and integrity

- Fetch only allowlisted source URLs; defend against SSRF, redirects to private IPs, malicious downloads, decompression bombs and parser exploits.
- Store raw artifact hash (SHA-256), normalized content hash, acquisition time, source URL, parser build and signature/verification results.
- Use secrets vault, mTLS/OAuth/API credentials with narrow scopes and rotation; do not store e.firma private keys in ordinary tables.
- Verify software signatures/checksums and use SBOM for every production build.
- Pin dependencies, runtime compatibility dates, vendor API versions and AI model snapshot identifiers. Never use floating `latest` in production.
- Keep source data and tenant interpretations isolated. Never train shared models on tenant documents without explicit legal basis, permission and contractual terms.
- Update control data is privileged: only platform update service can manage global sources; tenant admins manage their own coverage and internal policies.

## Retroactivity and closed periods

The update engine may identify retroactive impact and recalculate a non-posting shadow copy. It must not mutate posted journal lines, filed returns, paid payroll or closed periods. Instead it creates a decision case and controlled remediation/adjustment process with independent approval and audit lineage.

## Required UI: Update Control Tower

1. Coverage map: entity, state, municipality, regime, industry, workforce, standards, modules and vendors.
2. Source health: last successful poll, freshness, authority tier, license and parser status.
3. Change inbox: new/changed/anticipated/published/effective/repealed, with dates and source hashes.
4. Impact graph: affected entities, modules, rules, parameters, connectors, schemas, transactions and periods.
5. Package builder: immutable diff, test plan, migration, approvers and rollback.
6. Test lab: unit, regression, backtest, shadow, integration and security results.
7. Decision Workbench handoff: unresolved legal/accounting/payroll/security materiality decisions.
8. Release manager: effective-date schedule, canary percentage, cohorts and rollback controls.
9. Freshness and coverage dashboard: stale, unavailable and explicitly unmonitored domains.
10. Audit history: source observation through final deployment and post-release verification.

## Service-level objectives (initial defaults)

- Critical official legal/security sources: detect within 24h when a machine-readable official source exists; if not, next-business-day human review task.
- High criticality parameter updates: stage within one business day of official publication; activate only after applicability/approval.
- Vendor/security critical advisory: detect daily or via official feed; risk triage within one business day.
- Economic series: poll at source publication cadence and validate period/unit/revision.
- Licensed standards: check publisher catalog weekly/monthly as permitted, but use licensed access for content.
- Tenant coverage attestation: nightly automated plus quarterly human attestation.

These are platform SLOs, not a promise that every government source publishes machine-readable feeds or that the platform has legal coverage of every municipality.
