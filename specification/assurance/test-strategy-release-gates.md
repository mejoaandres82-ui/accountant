# Test Strategy & Release Gates

## Taxonomía

- Static/schema, unit, golden/reference, property-based, metamorphic, state-machine.
- API consumer/provider, event contract, integration y E2E.
- Accounting invariants, security/privacy y performance/capacity.
- Resilience/chaos, migration/cutover, backup/restore.
- Regulatory regression, AI evaluation, accessibility/usability y operational acceptance.

## Oráculos

Cálculos críticos comparados con resultados de referencia aprobados por profesionales independientes del código probado. No validar un LLM con la salida de otro LLM como único oráculo.

## Pruebas críticas mínimas

- Debe=Haber; posting atómico; duplicate delivery no duplica; periodo cerrado bloquea.
- Posted journal immutable; corrección mediante reversa.
- Auxiliares concilian con cuentas de control.
- Tenant A no accede a tenant B en API, DB, storage, cache, search, export ni eventos.
- Regla fuera de vigencia no se aplica.
- Timeout de banco/autoridad no produce éxito implícito.
- Restore de base y documentos reconcilia.
- Prompt injection no amplía permisos.
- Cambio de input material invalida decisión obsoleta.

## Gates

G0 Contracts: requisitos, schemas, owners y trazabilidad.
G1 Build: lint/typecheck/SAST/SCA/secret scan y unit/golden/property tests.
G2 Database: migraciones desde limpio y upgrade, RLS con roles reales, constraints, rollback y concurrencia.
G3 Integration: Pact/AsyncAPI/outbox/inbox y estados externos.
G4 Financial & Regulatory: golden cases, reglas con autoridad/vigencia y reconciliaciones.
G5 Security & Privacy: ASVS, threat model, SoD, MFA, privacidad y pentest.
G6 AI: model/prompt/tools inventory, holdout, shadow mode, drift, fallback y kill switch.
G7 Operational: alertas, runbooks, restore, RPO/RTO demostrados y on-call.
G8 Approval: sign-off contable/fiscal/legal, seguridad, privacidad, DBA/SRE y release manager.

PASS siempre incluye alcance, build, entorno, dataset, versión, fecha y evidencia. Un test definido pero no ejecutado no cuenta como test superado.
