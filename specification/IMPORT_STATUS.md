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
- Referencia de procedencia y SHA-256 de los dos paquetes originales y los 106 archivos en `specification/source-archive-provenance/`.

## Todavía pendiente: importar los bytes originales a Git

Los paquetes originales contienen 80 archivos v4 y 26 Trust & Integrity. La referencia de procedencia registra sus hashes y el SHA-256 por archivo, pero **no contiene los dos ZIP ni los 106 archivos fuente**. Falta subir esos bytes a GitHub con sus rutas originales y verificar que cada SHA-256 coincide desde un checkout limpio. Esta referencia no sustituye la importación íntegra.

- ZIP v4: 416,303 bytes; SHA-256 `c669f1bdb444e7bb004e3c17d80011dc273ec57903e2a86b207a5da319666b91`.
- ZIP Trust & Integrity: 58,652 bytes; SHA-256 `f510f1612a7324a0d950d33785df0097d7faf840234fe3f8133165c6e2a544ea`.
- 106 archivos extraídos; 2,113,816 bytes de contenido.
- Manifiesto por archivo: `specification/source-archive-provenance/SHA256SUMS.original.txt`.

Mantener abierto el Issue #1 hasta que los ZIP y los 106 archivos estén efectivamente versionados y verificados.

### Hallazgos de reconciliación

- OpenAPI fuente v4: 98 rutas / 105 operaciones; copia consolidada anterior: 73 rutas / 75 operaciones. Falta promover de forma controlada las 25 rutas y 30 operaciones ausentes.
- Migración 0001, Continuous Update Intelligence y el snapshot 2026-12-17 coincidieron byte por byte; otras copias consolidadas deben revisarse con diffs exactos.
- Migraciones 0003/0004 están en GitHub y se ejecutan en CI, pero su equivalencia byte a byte contra el ZIP original aún no está certificada.
- El validador versionado `validate_package_v4.py` es el gate v4. El `validate_package.py` no versionado conserva expectativas históricas; no usarlo como gate v4.

## Estado de runtime

- Las PR de foundation API/M27/M28, ruta al primer cliente y pipeline de despliegue están integradas en `main`.
- CI de API, validación estructural y PostgreSQL 17 pasó en el último commit de main.
- Worker `nodaltra-accounting-api`: no desplegado todavía.
- El deploy de producción es manual y está protegido por preflight. Bloqueado hasta provisionar PostgreSQL dedicado vacío, Hyperdrive dedicado, R2 habilitado + bucket privado y OIDC/CORS reales.
- No se reutiliza el Worker `nodaltra-api` ni el Hyperdrive compartido `nodaltra-postgres`.

## Producto y operación aún no completos

No está completo el sistema contable de 28 módulos. Faltan portal/UI de clientes y contadores, posting contable, cierres, cálculo/impuestos, nómina, conectores SAT/CFDI/bancos/IMSS, escaneo antimalware, aceptación documental, pruebas golden contables, integración/E2E, prueba de restore, pentest, monitoreo operativo y revisión profesional.

Consultar `docs/PRODUCTION_LAUNCH.md`. No introducir datos reales de clientes hasta cerrar los controles anteriores.
