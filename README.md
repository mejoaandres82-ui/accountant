# NODALTRA Accounting OS

**Estado:** especificación en etapa pre-implementación. El repositorio no contiene todavía una aplicación contable completa ejecutable ni una operación productiva certificada.

## Fuentes canónicas

- specification/v4/: baseline vigente de arquitectura, diseño, contratos y migraciones incorporados.
- specification/assurance/: contratos estrictos, invariantes, pruebas y criterios de aceptación.
- specification/trust-integrity/: seguridad, privacidad, exactitud financiera, respuesta a incidentes y confianza del cliente.
- history/v2/ y history/v3/: blueprints históricos; no implementar directamente desde ellos.

## Regla de desarrollo

Todo cambio debe estar ligado a un requisito, contrato de módulo/datos/lógica, control, prueba y evidencia. Un PASS estático no equivale a prueba runtime ni a autorización de producción.

## Estado de importación

Consulta specification/IMPORT_STATUS.md para distinguir archivos efectivamente incorporados de materiales que siguen en los paquetes ZIP fuente y necesitan importación íntegra.

## Prohibiciones de release

- No utilizar datos reales de clientes antes de superar aislamiento multiempresa, permisos, cifrado, backup/restore y pruebas de seguridad.
- No contabilizar sin evidencia, reglas aplicables, autorizaciones e invariantes.
- No permitir que IA sea autoridad normativa, aprobador legal ni calculadora final.
- No declarar SOC, ISO u otra certificación antes de la evaluación formal correspondiente.
