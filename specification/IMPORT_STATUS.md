# Estado de importación de artefactos

## Incorporado en GitHub en esta etapa

- Blueprint maestro v4.
- Migraciones SQL 0001, 0002 y 0005.
- Contrato OpenAPI.
- Documentos Day Zero, migración/cutover, Decision Workbench y actualización continua.
- Blueprints maestros v2 y v3 en history/.
- Addenda de Assurance y Trust/Integrity en forma de documentos de arquitectura.

## Pendiente de importar desde el paquete fuente v4

El ZIP fuente v4 contiene 80 archivos y debe expandirse íntegramente para incorporar los siguientes artefactos exactos:

- Migraciones 0003 y 0004.
- Catálogos completos de módulos, tareas, controles y pruebas.
- Diccionario de datos completo y matriz de trazabilidad.
- Contratos de módulos, tipos de eventos y todos los JSON Schemas.
- Matriz de privilegios y documentación completa de despliegue.
- Scripts de construcción, enriquecimiento y validación.
- Documentación técnica restante y manifiesto SHA-256.

El repositorio todavía no debe considerarse una copia íntegra del ZIP fuente. No se han sustituido los archivos faltantes por versiones anteriores.

## Pendiente de importar desde Trust & Integrity v1

El ZIP Trust & Integrity contiene 26 archivos. Se incorporó su contenido arquitectónico principal, pero quedan por importar los catálogos CSV exactos, esquemas JSON, configuraciones YAML y validador original si no aparecen todavía en el árbol.

## Estado técnico

- Repositorio público: sí, a petición expresa del propietario.
- Aplicación web/API: no implementada aquí.
- Migraciones SQL ejecutadas: no.
- Pruebas PostgreSQL/runtime: no.
- Pentest/restauración/validación profesional: no.
- Producción: no autorizada.

La carga restante debe hacerse desde los ZIP fuente v4 y Trust & Integrity, conservando hashes, rutas y nombres originales.
