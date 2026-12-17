# Trust & Integrity Release Gates

G0 Contracts: baseline, owners, IDs, schemas, trazabilidad y fuentes canónicas.
G1 Security/privacy: threat model, tenant tests, RLS/FORCE RLS con runtime, MFA, secretos, data flows y subprocesadores.
G2 Financial integrity: cero journal imbalance, duplicate effect, unauthorized posting, incomplete lineage o mutación de history.
G3 Regulatory: fuentes primarias, localizador, jurisdicción, publicación, vigencia, alcance, aprobación y golden tests.
G4 AI: model/prompt/tools inventory, holdout, shadow mode, drift, fallback y kill switch; medir false acceptance y abstención por clase.
G5 Resilience: backup restore, RPO/RTO medidos, outbox/inbox, retries, DLQ, timeouts y runbooks.
G6 Production: sign-off de contabilidad/fiscal/legal, seguridad, privacidad, DBA/SRE, owner y release manager según scope.

P0 bloquea release: cross-tenant disclosure, payment/filing no autorizado, duplicate financial effect, ledger corruption, pérdida de audit evidence o false success externo. Un control crítico sin evidencia vigente se considera UNKNOWN/BLOCK, no PASS.
