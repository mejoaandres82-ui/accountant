# V4 Baseline Audit Findings

El baseline v4 supera validación estructural estática reportada en su VALIDATION_REPORT. Ese resultado no demuestra ejecución de PostgreSQL, integraciones, E2E, precisión fiscal ni seguridad productiva.

Hallazgos que se deben resolver antes de declarar la especificación totalmente consistente:
1. Algunas guías documentales mantienen conteos antiguos: aceptación 392/447 frente a 533; API 73/58/26 frente a 98 rutas/94 eventos/28 módulos.
2. En CSV existen enums mezclados en severidad, automation_mode y release_blocking.
3. El catálogo de eventos no es un documento AsyncAPI completo.
4. La suite enumerada está concentrada en E2E, integración y negative security; faltan catálogos explícitos para golden, property, performance, resilience, restore, migration y AI evaluation.
5. Algunos JSON Schemas no cierran todos los objetos anidados o dejan payloads genéricos.
6. JSON Schema no demuestra invariantes cross-row: balance, autorización, periodo abierto, entidad, aprobación ni reconciliación.
7. Migraciones y escenarios todavía requieren ejecución contra PostgreSQL real y servicios simulados/externos.
8. Fuentes normativas con estado pendiente no deben activar reglas dependientes.

No ocultar ni reemplazar estos hallazgos; generar el manifest y los conteos desde los artefactos canónicos al completar la importación del ZIP v4.
