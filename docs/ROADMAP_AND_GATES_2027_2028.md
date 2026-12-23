# Roadmap, gates y plan de validación 2027–2028

**Producto:** NODALTRA Accounting OS  
**Estado actual:** fundación técnica probada parcialmente; aún no desplegada como servicio contable.  
**Regla:** priorizar evidencia verificable y primer cliente pagador sobre expansión prematura de módulos.

## 1. Estado inicial comprobado

Repositorio:
- mejoaandres82-ui/accountant
- Rama principal: main
- Visibilidad: pública
- Worker: nodaltra-accounting-api, no desplegado
- Último commit revisado al preparar este roadmap: f7ba9118037fe8161f3e545b1225012ed0813aa3

Fundación ya integrada:
- API OIDC/JWKS.
- Contexto de organización, membresía y permisos.
- Registro de referencias externas de documentos sin copiar ni almacenar los archivos.
- Migraciones de trabajo 0001–0007, incluida la tabla de referencias gestionadas por el cliente.
- M27 Continuous Update Intelligence.
- M28 Day Zero / ciclo de negocio.
- Pruebas de PostgreSQL 17 para migraciones, RLS, aislamiento de tenants y auditoría.
- Typecheck y pruebas unitarias de API.
- Pipeline manual y preflight de despliegue.

En la revisión, los cuatro workflows asociados al último commit de main estaban completados con resultado success: validación de especificaciones, API typecheck/tests y PostgreSQL migration/tenant-security tests (dos ejecuciones de validación de especificaciones).

Esto acredita únicamente esos workflows y ese commit; no implica despliegue, certificación contable ni auditoría de seguridad externa.

## 2. Bloqueos reales

### Infraestructura

- R2 se retira deliberadamente del alcance activo hasta que exista presupuesto. No se crea bucket ni se incurre en coste de almacenamiento.
- Falta PostgreSQL dedicado y vacío para Accounting OS.
- Falta Hyperdrive dedicado nodaltra-accounting-postgres.
- Falta configuración real OIDC/JWKS.
- Falta frontend con origen HTTPS y CORS exacto.
- Faltan secretos y variables protegidos en GitHub Environment production.

No reutilizar el Worker o Hyperdrive compartido de otra aplicación ni bases de otros productos.

### Integridad documental

- La referencia de procedencia contiene hashes de los dos ZIP y de 106 archivos, pero los ZIP y los 106 bytes fuente no están incorporados.
- El paquete v4 original registra 98 rutas / 105 operaciones OpenAPI, frente a una copia consolidada anterior de 73 rutas / 75 operaciones. Hay que reconciliar 25 rutas y 30 operaciones.
- Las migraciones actuales 0003/0004 funcionan en los tests existentes, pero no están certificadas byte a byte frente a sus archivos fuente originales.
- Mantener abierto el Issue #1 hasta completar importación y verificación desde checkout limpio.

### Producto

- No existe portal completo de despacho y empresa.
- No se ha implementado la aceptación documental posterior al escaneo antimalware.
- No están completos contabilización, impuestos, cierres, nómina ni integraciones SAT/CFDI/bancos/IMSS.
- No existe todavía un corpus contable gold aprobado por un profesional responsable.
- Faltan integración/E2E, restore drill, revisión/pentest y manuales operativos.

## 3. Plan de trabajo por puertas

### Gate 0 — preservar y reconciliar la fuente

**Objetivo:** que la implementación posterior no se desvíe de las especificaciones canónicas.

Tareas:
1. Importar los ZIP originales y sus 106 archivos con rutas originales.
2. Validar SHA-256 de cada ZIP y cada archivo en un checkout limpio.
3. Ejecutar los validadores originales v4 y Trust & Integrity.
4. Comparar las migraciones 0003/0004 con los originales.
5. Importar y reconciliar catálogo de módulos, tareas, controles, pruebas, diccionario, schemas, eventos y OpenAPI.
6. Resolver diferencias con decisiones registradas; conservar la historia v2/v3.
7. Recalcular el mapa provisional de capacidades y confirmar contratos.
8. Mantener Issue #1 abierto hasta cumplir todos los criterios.

**Aceptación:** 106/106 artefactos verificados; validadores originales pasan; manifiestos coinciden; OpenAPI y catálogo conciliados; ninguna historia fuente descartada.

### Gate 1 — staging seguro sin almacenamiento de archivos

**Objetivo:** tener un entorno aislado y repetible sin asumir un coste de almacenamiento documental.

Tareas:
1. Mantener R2 deshabilitado y ausente de Wrangler, preflight y despliegue.
2. Crear PostgreSQL dedicado y Hyperdrive dedicado para identidad, tenant, referencias y auditoría.
3. Configurar OIDC real, roles, issuer, audience y JWKS.
4. Crear entornos production/staging separados y guardar secretos fuera del repositorio.
5. Desplegar primero a staging con datos sintéticos.
6. Ejecutar migraciones 0001–0007 desde cero y probar health/readiness.
7. Validar CORS, rotación de secretos y permisos.
8. Verificar que las referencias solo acepten HTTPS y proveedores permitidos; el servidor no debe descargar, proxyar ni procesar archivos.
9. Revisar que los enlaces fuente estén restringidos a usuarios/grupos autorizados y definir revocación en el proveedor del cliente.
10. Ejecutar restore drill de metadatos y verificar logs, métricas, alertas y runbooks.

**Aceptación:** deploy staging reproducible; los bytes del documento nunca entran al sistema; referencias solo aparecen dentro del tenant y rol autorizados; URLs completas no aparecen en listados, logs, audit events ni outbox; restauración de metadatos exitosa documentada; sin secretos en logs o Git.

### Gate 2 — Customer-managed Document Operations Desk

**Objetivo:** entregar un circuito documental útil sin comprar almacenamiento propio.

Alcance:
- Onboarding de empresa y entidad legal.
- Registro de URL privada de origen, proveedor, entidad, tipo y nombre.
- Estado `pending_review` y tareas de acceso/faltantes.
- Filtros, paginación y detalle de metadatos.
- Apertura de la fuente en el proveedor del cliente.
- Revisión humana y registro de quién revisó qué referencia y cuándo.
- Workbench del contador para solicitar corrección o marcar que necesita acceso.
- Auditoría y reporte de expediente.

**Fuera de alcance en esta fase:** carga binaria, descarga, preview, OCR, antivirus y extracción automática. Requieren una ruta de procesamiento autorizada y presupuesto.

**Aceptación:**
- Cada referencia conserva URL privada, proveedor, nombre, tipo, entidad, autor, fecha, tenant e idempotency hash.
- Las URL completas no aparecen en listados, logs, audit events ni outbox; solo el detalle autorizado devuelve el enlace.
- Se bloquean esquemas no HTTPS, dominios no permitidos y URLs con credenciales.
- La persona revisora confirma el acceso en el proveedor del cliente; NODALTRA no certifica contenido o disponibilidad.
- No hay acceso cruzado entre tenants y los permisos `document.read` / `document.read_own` se aplican.
- El flujo completo pasa pruebas E2E.
- Un despacho piloto confirma utilidad y paga por el alcance.

### Gate 3 — accounting core

**Objetivo:** preparar y revisar contabilidad con controles determinísticos.

Alcance:
- Catálogo de cuentas versionado.
- Operaciones y contrapartes.
- Asientos de doble partida.
- Débitos = créditos.
- Periodos y bloqueos.
- Reversas y ajustes.
- Conciliación bancaria y documental.
- Excepciones y aprobaciones.
- Balanza y exportación de pólizas.

**Pruebas gold obligatorias:**
- asiento balanceado y no balanceado;
- duplicidad de CFDI y pago;
- parcialidades y complementos;
- notas de crédito y reversas;
- centavos, monedas y redondeo;
- devengación y periodo incorrecto;
- cuenta inexistente o bloqueada;
- periodo cerrado;
- conciliación exacta y ambigua;
- RLS, permisos, idempotencia y concurrencia.

**Aceptación:** casos diseñados y revisados por contador; resultados esperados congelados y versionados; cualquier cambio de regla exige regresión completa.

### Gate 4 — obligaciones y reglas fiscales

**Objetivo:** preparar cumplimiento con trazabilidad, no prometer automatización legal prematura.

Alcance:
- Calendario por entidad y régimen confirmado.
- Fuente oficial, fecha y vigencia de cada regla.
- Cálculo determinístico donde exista especificación aprobada.
- Borrador de obligación y paquete de evidencia.
- Revisión profesional.
- Exportación y seguimiento de acuses.
- Integración autorizada con proveedor cuando exista contrato y base legal.

**Aceptación:** reglas con fuente oficial y versión; casos gold; revisión fiscal; aprobación humana; acuses vinculados al periodo; procedimiento de reversión y corrección.

### Gate 5 — escala 2028

- Integraciones de bancos, PAC, nómina y plataformas contables.
- Cierre continuo.
- Analítica y flujo de caja.
- API para aliados.
- Multi-sucursal y despachos de mayor volumen.
- Automatización avanzada con evaluación por agente.
- Expansión geográfica solo con mapa regulatorio independiente.

**Aceptación:** retención y margen bruto saludables, seguridad monitoreada y cada nuevo módulo con pruebas y owner operativo.

## 4. Plan comercial de validación

### Primera cohorte

Vender a un despacho que experimente dolor documental. No vender un ERP completo.

**Experimento:**
- 20 contactos de despacho personalizados.
- 5 entrevistas con preguntas de proceso.
- 3 mapas de flujo y línea base.
- 1 piloto pagado de alcance fijo.
- 1 métrica de mejora medida por el despacho.

### Datos que se pueden recopilar en entrevistas

- Número de empresas atendidas.
- Número medio de documentos mensuales por empresa.
- Porcentaje de documentos tardíos.
- Tiempo de seguimiento por expediente.
- Horas de preparación del cierre.
- Tipos de documento frecuentes.
- Sistemas actuales.
- Tasa de correcciones/retrabajo.
- Presupuesto y proceso de compra.

No recopilar RFC, e.firma, CSD, cuentas bancarias, declaraciones, XML reales, URLs con tokens de acceso o credenciales de terceros durante la prospección.

### Criterios de aceptación del piloto

- Alcance, exclusiones, precio y fechas firmados.
- Responsable del despacho y de la empresa.
- Datos sintéticos/anonimizados durante demostración.
- Contrato de tratamiento y controles antes de recibir datos reales.
- Línea base y métricas acordadas.
- Resultado final comparable.
- Sin prometer efectos fiscales que no se han implementado.

## 5. Indicadores y umbrales

Los siguientes son objetivos de diseño para acordar con cada piloto, no resultados ya obtenidos:

| Métrica | Cómo se mide | Decisión que informa |
|---|---|---|
| Tiempo solicitud–recepción | Hora de solicitud a documento aceptado | Valor del portal |
| Expediente completo al corte | Documentos requeridos recibidos / requeridos | Calidad de seguimiento |
| Minutos humanos por expediente | Tiempo registrado por paso | ROI del despacho |
| Tasa de corrección de extracción | Campos corregidos / campos extraídos | Calidad del OCR/IA |
| Tasa de falsos positivos | Alertas incorrectas / alertas revisadas | Ruido de reglas |
| Conciliación confirmada | Matches confirmados / candidatos | Calidad de conciliación |
| Errores contables escapados | Errores detectados posterior a aprobación | Gate de calidad |
| Incidentes de acceso | Incidentes y pruebas negativas | Gate de seguridad |
| Costo variable por empresa | OCR, modelo, storage, soporte | Margen bruto |
| Retención del despacho | Cohortes activas vs canceladas | PMF y expansión |

No establecer porcentaje de automatización como KPI primario. Priorizar calidad, tiempo ahorrado, adopción recurrente y margen.

## 6. Reparto de responsabilidades

| Rol | Responsable |
|---|---|
| Product owner | Fundador |
| Arquitectura y seguridad de aplicación | Ingeniería |
| Revisión contable y casos gold | Contador responsable del piloto |
| Interpretación fiscal | Especialista fiscal autorizado |
| Privacidad y contratos | Asesor legal |
| Despliegue y operación | Owner técnico con acceso controlado |
| Ventas y entrevistas | Fundador |
| Aprobación de cambios críticos | Responsable de dominio + control de release |

Una persona puede ocupar más de un rol durante el inicio, pero no debe aprobar su propia acción crítica sin un segundo control cuando el riesgo lo requiera.

## 7. Release checklist

- [ ] Importación y hashes 106/106.
- [ ] Validadores originales pasan.
- [ ] OpenAPI y catálogo reconciliados.
- [ ] PostgreSQL dedicado y Hyperdrive dedicado.
- [ ] R2 permanece deshabilitado y ausente de Wrangler/preflight; no hay gasto de almacenamiento en el alcance actual.
- [ ] Referencias HTTPS privadas, control de acceso en el proveedor del cliente y no-descarga verificados.
- [ ] OIDC real, permisos, CORS y secrets.
- [ ] Pruebas tenant-isolation y seguridad.
- [ ] Backup/restore probado.
- [ ] Portal y E2E completos para el alcance de referencias externas.
- [ ] Accounting golden tests revisados.
- [ ] Revisión contable y fiscal del flujo.
- [ ] Monitoreo, incident response y runbooks.
- [ ] Contratos y aviso de privacidad.
- [ ] Staging aprobado antes de producción.

## 8. Política de comunicación comercial

Estados permitidos:
- **Especificado:** existe requisito documentado.
- **Implementado:** código presente.
- **Probado:** pruebas identificadas pasan.
- **Desplegado:** ambiente y URL verificados.
- **Piloto:** usuario real autorizado completó flujo controlado.
- **Producción:** gates técnicos, legales, contables y operativos aprobados.

No usar “funciona”, “está integrado”, “cumple automáticamente” o “listo para producción” cuando el estado solo sea especificado o probado en entorno local/CI.
