# Security & Privacy Architecture

## Trust boundaries

Cliente/dispositivo, edge/API, backend/workers, PostgreSQL/R2/colas, administración privilegiada y proveedores externos son zonas distintas. Todo input, archivo, evento, integración y resultado de IA se considera no confiable hasta verificarlo.

## Identidad y acceso

- OIDC; MFA obligatorio para personal privilegiado, soporte, DBA, despliegue y aprobadores críticos.
- Step-up auth para exportación masiva, pago, cambio de beneficiario, filing, roles y llaves.
- RBAC + ABAC: organización, entidad, objeto, campo, propósito, sensibilidad, estado y vigencia.
- JIT access para soporte, con ticket, motivo, scope, expiración, aprobación y auditoría.
- No cuentas compartidas; identidades de servicio por ambiente.

## Multi-tenant

- organization_id/legal_entity_id obligatorios en datos tenant-scoped.
- Foreign keys compuestas dentro del mismo tenant.
- RLS y FORCE RLS en PostgreSQL.
- Runtime sin superuser, BYPASSRLS, ownership ni DDL.
- Tenant context validado y transaction-local, nunca confiado del body.
- Probar APIs, DB, R2, caché, búsqueda/vector, colas, reportes, exportaciones y backups.
- Revisar SECURITY DEFINER, jobs globales y operaciones de soporte como caminos privilegiados.

PostgreSQL documenta que superusuarios y BYPASSRLS omiten RLS, y los owners pueden hacerlo salvo FORCE ROW LEVEL SECURITY. RLS no sustituye grants ni autorización de negocio.

## Cifrado y secretos

- TLS moderno en tránsito; cifrado en reposo DB, objetos y backups.
- Datos RESTRICTED: envelope encryption con DEK/KEK, separación por tenant/dominio, KMS, rotación y auditoría.
- Nunca guardar llaves privadas, e.firma, tokens bancarios o passwords en tablas ordinarias, logs o bundles cliente.
- Redactar PII, secretos y documentos en logs, traces y analytics.
- Buckets privados, signed URLs de corta vida, scoped y autorizadas server-side.

## Archivos y agentes

- Allowlist de formatos, magic bytes, límites, antivirus/sandbox y cuarentena.
- El documento no puede instruir al agente para revelar secretos o invocar herramientas.
- No entregar SQL general, secretos, exportación irrestricta o posting directo a LLMs.
- Registrar provider/model/version, prompt, herramientas, data scopes y evaluación.
- No usar datos de clientes para training externo sin contrato, base jurídica y autorización.

## Privacidad

Identificar responsable/encargado por finalidad. DPA, aviso, finalidades, minimización, subencargados, transferencias, derechos ARCO, retención, legal hold, devolución/borrado y notificación de incidentes deben definirse con asesoría legal mexicana.
