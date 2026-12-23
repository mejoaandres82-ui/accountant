# Estado de importación y ejecución

## Incorporado en GitHub

- Blueprint maestro v4 y documentos consolidados de Day Zero, readiness, Decision Workbench, cutover, actualización continua y Update Control Tower.
- Migraciones de trabajo SQL 0001–0006:
  - 0001: esquema base (incluye corrección de constraint duplicado).
  - 0002: privilegios y posting controlado.
  - 0003: Continuous Update Intelligence / M27.
  - 0004: inicialización del ciclo de negocio / M28.
  - 0005: requisitos y flujos Day Zero.
  - 0006: seguridad de runtime, contexto de tenant, permisos, RLS, idempotencia, audit/outbox.
- API Worker OIDC/JWKS: health, memberships, legal entities y recepción documental en cuarentena.
- Pruebas PostgreSQL 17 de migraciones, esquema, RLS, aislamiento y auditoría.
- Typecheck y pruebas unitarias de API.
- Ruta comercial inicial y workflow manual de despliegue con controles previos.

## Todavía pendiente: importación íntegra de las fuentes originales

Los paquetes originales contienen 80 archivos v4 y 26 Trust & Integrity. Esta lista de archivos consolidados NO sustituye el import íntegro de esos dos paquetes.

Falta incorporar/verificar en GitHub los dos ZIP originales y los 106 archivos expandidos con sus rutas y SHA-256 por archivo. También falta la verificación de byte-identidad entre las migraciones/contratos de trabajo y cada archivo original. Mantener abierto el Issue #1 hasta que existan evidencias verificables en un checkout limpio.

### Hallazgos de reconciliación ya identificados

- El OpenAPI fuente v4 declara 98 rutas y 105 operaciones; la copia consolidada anterior declara 73 rutas y 75 operaciones. Falta revisar y promover de forma controlada las 25 rutas y 30 operaciones ausentes.
- Migración 0001, Continuous Update Intelligence y el snapshot 2026-12-17 habían coincidido byte por byte; otras copias tenían diferencias de un carácter que requieren diff exacto.
- Los nuevos archivos de migración 0003/0004 ya están en GitHub y CI los ejecuta, pero su equivalencia byte a byte contra los archivos homónimos del ZIP fuente todavía no está certificada.
- El validador versionado `validate_package_v4.py` es el gate v4. El `validate_package.py` no versionado dentro de v4 contiene expectativas históricas y se conserva como evidencia, no como gate actual.

## Estado de runtime

- Las PR de foundation API/M27/M28 y ruta al primer cliente están integradas en `main`.
- CI de API y PostgreSQL pasó en la rama revisada antes del merge.
- Worker `nodaltra-accounting-api`: no desplegado todavía.
- Producción: bloqueada deliberadamente hasta contar con PostgreSQL dedicado, Hyperdrive dedicado, R2 habilitado y bucket privado, OIDC y validación de release.
- El Worker existente `nodaltra-api` y su Hyperdrive no se reutilizan para contabilidad: la base debe aislarse.

## Producto y operación aún no completos

No está completo el sistema contable de 28 módulos. Faltan portal/UI de clientes y contadores, posting contable, cierres, cálculo/impuestos, nómina, conectores SAT/CFDI/bancos/IMSS, escaneo antimalware, aceptación documental, pruebas golden contables, integración/E2E, prueba de restore, pentest, monitoreo operativo y revisión profesional.

El workflow manual y sus requisitos están descritos en `docs/PRODUCTION_LAUNCH.md`. No introducir datos reales de clientes hasta cerrar los controles anteriores.
