# Trust & Integrity Control Tower — UI Specification

Roles: Security Admin, Privacy Owner, Controller/Accountant, Release Manager, Customer Admin y Auditor.

Paneles:
- Security Posture: MFA, roles privilegiados, JIT, RLS, cross-tenant attempts, vulnerabilidades, llaves, exportaciones, accesos de soporte.
- Privacy: inventario, finalidades, retención, legal holds, ARCO, transferencias, subprocesadores e incidentes.
- Financial Integrity: journals, duplicados, linaje, diferencias de submayor/banco, excepciones y reglas vencidas.
- AI Assurance: modelo/prompt/tools, precision, false acceptance, abstention, overrides, reversals, drift y kill switch.
- Recovery: backups, restores, RPO/RTO, colas, DLQ y proveedores.
- Release Assurance: gates, requisitos/tests huérfanos, defectos P0/P1, aprobaciones, SBOM y artifact hash.

No usar un score global de seguridad/precisión. Estados: PASS, WARN, REVIEW, BLOCK, UNKNOWN, NOT_APPLICABLE. UNKNOWN/stale nunca se muestra como PASS. Cada indicador debe abrir evidencia real y mostrar build, fecha, owner, versión de regla y alcance.

Customer Trust Center muestra sólo datos del propio tenant: subprocesadores, DPA, accesos/soporte, exportaciones, incidentes comunicables, pruebas de restore compartibles, controles y limitaciones. Nunca revela datos de otros clientes ni detalles explotables.
