# Incident Response, Backup & Recovery

## Severidad

SEV-0: cross-tenant exposure, key compromise, unauthorized/duplicate payments at scale, ledger/audit corruption, material data loss.
SEV-1: privileged account compromise, RESTRICTED data exposure, critical control disabled, material production calculation error, ransomware/core outage.
SEV-2: limited contained exposure or partial integration failure with reconciliation pending.
SEV-3: anomaly without confirmed impact and with effective compensating control.

## Respuesta

Detectar; abrir incident ID; preservar evidencia; nombrar incident commander; contener (revoke, isolate, pause posting/payments); determinar tenants/datos/periodos afectados; evaluar obligaciones legales/contractuales; remediar; restaurar; reconciliar operaciones externas y ledger; comunicar; hacer root cause analysis y retest independiente.

La notificación al cliente responsable debe iniciarse al existir indicio razonable de afectación, sin esperar al informe forense final. El SLA exacto debe aprobarse jurídicamente; no confundir SLA contractual con plazo legal para titulares/autoridad.

## Backups

Backups de PostgreSQL, documentos, configuración y reglas; cifrados, separados de producción y con credenciales distintas. Restore trimestral como política propuesta; verificar hashes, constraints, RLS, permisos, ledger, archivos, outbox/inbox y reconciliación.

Objetivos iniciales sujetos a BIA y pruebas: core ledger RPO 15 min/RTO 4 h; captura documental RPO 1 h/RTO 8 h. No anunciar ni contratar hasta demostrar en simulacro.

Después de restore/incident: congelar posting afectado, reconciliar último commit/evento, revisar idempotency keys, consultar banco/autoridad antes de repetir efectos, corregir con reversas/ajustes autorizados y reabrir solo con evidencia.
