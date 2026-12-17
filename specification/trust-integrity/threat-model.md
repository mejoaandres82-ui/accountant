# Threat Model

Amenazas prioritarias:
1. Cross-tenant BOLA/IDOR en APIs.
2. RLS bypass por owner, superuser, BYPASSRLS o SECURITY DEFINER.
3. Robo de identidad privilegiada.
4. Abuso interno o de soporte.
5. Archivo malicioso, ZIP bomb y prompt injection.
6. Exfiltración por LLM, logs, vector store o proveedor.
7. Alteración de audit trail.
8. Sustitución de cuenta de proveedor.
9. Pago duplicado/replay/webhook falso.
10. SSRF/unsafe API consumption.
11. Dependencia o build comprometido.
12. Backup expuesto/no restaurable.
13. Borrado antes de retención legal.
14. Regla errónea o fuera de vigencia.
15. Alucinación aceptada como hecho financiero.
16. Posting parcial, duplicado o no autorizado.
17. Timeout marcado falsamente como éxito.
18. Producción copiada a dev/staging.

Pruebas de abuso: manipular UUID/tenant; solicitar documentos ajenos; replay de eventos; abrir signed URLs expiradas; saltar SoD; cambiar beneficiario antes de pago; instrucción maliciosa dentro de PDF; acceso a vector store ajeno; restauración con eventos pendientes; activar regla antes de vigencia.

Cada amenaza debe tener owner, activo, vector, impacto, controles preventivos/detectivos, respuesta, pruebas, riesgo residual y aceptación. Amenazas críticas abiertas bloquean release.
