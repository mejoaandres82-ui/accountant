# NODALTRA Accounting OS

**Estado:** especificación de ingeniería en etapa pre-implementación.

Este repositorio reúne la arquitectura funcional y técnica, catálogos, contratos, migraciones SQL, controles de seguridad, investigación y criterios de aseguramiento de NODALTRA Accounting OS.

## Alcance del repositorio

- Blueprint v4: 28 módulos, 268 tareas, 215 controles, modelo de datos, contratos OpenAPI/eventos y migraciones 0001–0005.
- Assurance: requisitos, lógica, pruebas, trazabilidad, criterios de aceptación y evidencia.
- Trust & Integrity: seguridad, privacidad, aislamiento multiempresa, exactitud financiera, recuperación y gates de producción.
- Historial v2/v3: snapshots anteriores, únicamente para trazabilidad.

## Advertencia de estado

Los artefactos describen el sistema que debe construirse. No equivalen a una aplicación contable completa implementada. Las migraciones y pruebas de runtime deben ejecutarse contra PostgreSQL real; las integraciones, pruebas de seguridad, cálculos profesionales y controles productivos deben verificarse antes de utilizar datos reales o declarar producción.

## Política de trabajo

1. Cada módulo se implementa contra contratos aprobados.
2. Cada cálculo material debe ser determinista, trazable y reproducible.
3. Cada efecto financiero debe ser atómico e idempotente.
4. Cada acceso a datos debe validar tenant, entidad, objeto y permiso.
5. Ningún release pasa a producción con fallos críticos de aislamiento, autorización o integridad financiera.

## Estructura

`specification/v4/` — baseline canónico.  
`specification/assurance/` — contratos estrictos y aseguramiento.  
`specification/trust-integrity/` — seguridad, privacidad y exactitud.  
`history/v2/`, `history/v3/` — versiones anteriores.
