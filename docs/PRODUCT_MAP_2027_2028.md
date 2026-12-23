# Product map — NODALTRA Accounting OS

**Estado:** mapa conceptual de producto para 2027–2028.  
**Regla de reconciliación:** este mapa no sustituye el catálogo canónico de 28 módulos del paquete original v4. Antes de renombrar, fusionar o implementar módulos, importar los 106 archivos fuente, validar sus hashes y reconciliar el catálogo original. Este documento organiza capacidades de negocio como mapa provisional.

## 1. Recorrido integral del usuario

### A. Inicio de relación — Day Zero

1. El despacho crea un workspace.
2. Invita al responsable de la empresa.
3. La empresa declara sus entidades legales y sucursales.
4. Se documenta régimen y contexto fiscal con revisión profesional.
5. Se asignan responsables, permisos, calendario, sistemas y alcance contractual.
6. Se aprueba tratamiento de datos, retención y canales de recepción.
7. Se abre una lista de requisitos de alta.

**Salida:** expediente de alta versionado, responsables, políticas y obligaciones iniciales.  
**Control:** ninguna entidad pasa a operación solo por haber sido creada; se requiere revisión del perfil y autorización.

### B. Operación diaria — almacenamiento gestionado por el cliente

1. La empresa conserva CFDI, PDF, XML, fotografías y estados de cuenta en su propio proveedor de archivos.
2. Registra en Accountant OS un enlace HTTPS privado, entidad, tipo y nombre visible.
3. La API valida esquema, proveedor permitido, tenant, entidad y permisos; no solicita ni descarga el archivo.
4. El registro queda en `pending_review`; el contador abre el proveedor externo.
5. El contador confirma manualmente que el archivo existe, corresponde a la entidad y es accesible solo a las personas autorizadas.
6. La persona responsable revisa el contenido directamente en el proveedor del cliente y registra el resultado en el flujo de trabajo.
7. El sistema solicita faltantes o abre una excepción y mantiene evidencia de la decisión.

**Salida:** referencia y decisión de revisión trazables; el archivo original permanece bajo control del cliente.  
**Control:** Accountant OS no certifica que el archivo exista, sea seguro o siga accesible. No se acepta ni contabiliza contenido que la persona revisora no haya comprobado en el repositorio fuente.

### C. Corte mensual y cierre

1. Se recopilan operaciones y documentos del periodo.
2. Se detectan faltantes, duplicados y diferencias.
3. Se preparan propuestas de clasificación y pólizas.
4. Se ejecutan conciliaciones de bancos y submayores.
5. El contador revisa excepciones y asientos.
6. Se verifica balance, periodificación, reversas y corte.
7. Se genera balanza, reportes y paquetes de evidencia.
8. El cierre se aprueba y bloquea conforme a política; toda reapertura queda auditada.

### D. Cumplimiento fiscal

1. Se identifica obligación por entidad, régimen y periodo.
2. El motor selecciona la versión de regla efectiva.
3. Se reúne evidencia fuente.
4. Se valida consistencia entre CFDI, contabilidad y pagos.
5. Se generan cálculos y borradores explicables.
6. Se resuelven excepciones.
7. El profesional revisa y autoriza la presentación por el canal legal correspondiente.
8. Se conserva acuse, resultado, versión de cálculo y evidencia.

**No automatizar presentación, firma o envío de obligaciones hasta cerrar los gates legales, técnicos y de exactitud.**

### E. Inteligencia financiera

- Variaciones de ingresos, gastos y margen.
- Cuentas por cobrar y pagar vencidas.
- Previsión de caja con rango y supuestos visibles.
- Desviaciones presupuestarias.
- Escenarios de liquidez.
- Recomendaciones explicadas y trazadas a los datos que las soportan.

## 2. Mapa provisional de 28 capacidades

Los nombres siguientes son una taxonomía de producto para organizar el roadmap, no una afirmación de que estos sean los nombres ni el orden del catálogo v4 original.

| ID | Capacidad | Trabajo principal | Prioridad |
|---|---|---|---|
| C01 | Workspace multiempresa | Tenant, despacho, empresa y sucursales | P0 |
| C02 | Identidad y acceso | OIDC, miembros, roles, permisos y sesiones | P0 |
| C03 | Day Zero / alta | Perfil empresarial, entidades y checklist de alta | P0 |
| C04 | Consentimiento y privacidad | Avisos, autorizaciones, contratos y retención | P0 |
| C05 | Portal del cliente | Alta guiada, registro de referencias privadas, estado y solicitudes | P0 |
| C06 | Referencias documentales | URL HTTPS permitida, proveedor, metadatos, idempotencia y trazabilidad; sin bytes | P0 |
| C07 | Extracción documental | OCR/campos/confianza solo cuando exista una vía autorizada de procesamiento; no activa en modo sin almacenamiento | P2 |
| C08 | Validación y expediente | Verificación humana de acceso, completitud, duplicados declarados y versionado | P0 |
| C09 | Calendario de obligaciones | Fechas, responsables, dependencias y alertas | P1 |
| C10 | Inteligencia regulatoria | Fuentes, cambios, reglas y vigencias | P1 |
| C11 | Registro CFDI | XML, emisor, receptor, UUID, estatus y complementos | P1 |
| C12 | Cuentas por pagar | Facturas de proveedor, vencimientos y pagos | P1 |
| C13 | Cuentas por cobrar | Ingresos, cobranza y complementos de pago | P1 |
| C14 | Bancos y tesorería | Importación autorizada, saldos y movimientos | P1 |
| C15 | Clasificación de operaciones | Propuesta basada en reglas y contexto | P1 |
| C16 | Catálogo de cuentas | Plan contable, mapeos y vigencias | P1 |
| C17 | Diario y mayor | Asientos, líneas, periodos y reversas | P1 |
| C18 | Conciliaciones | Banco, CFDI, cobros, pagos y submayores | P1 |
| C19 | Cierre de periodo | Checklist, corte, ajustes y bloqueo | P1 |
| C20 | Motor fiscal | Cálculos, reglas versionadas y borradores | P2 |
| C21 | Presentación y acuses | Control de autorización, envío y evidencia | P2 |
| C22 | Nómina y seguridad social | Conectores y expedientes de nómina/IMSS | P2 |
| C23 | Activos fijos | Altas, depreciación, bajas y evidencia | P2 |
| C24 | Inventario y costos | Existencias, costo, mermas y asientos de control | P2 |
| C25 | Gastos y comprobación | Gastos de personal, viáticos y políticas | P2 |
| C26 | Reportes y CFO insights | Estados, variaciones, caja y escenarios | P2 |
| C27 | Workbench y colaboración | Tareas, excepciones, revisión y comentarios | P0/P1 |
| C28 | Integraciones y API | Adaptadores, webhooks, eventos y permisos | P1/P2 |

### Orden real de implementación

- **P0:** seguridad, multiempresa, alta, privacidad, referencias externas, revisión y tareas.
- **P1:** CFDI estructurado, calendario, cuentas por pagar/cobrar, bancos, clasificación, ledger, conciliaciones y cierre.
- **P2:** cálculo fiscal y presentación controlada, nómina, activos, inventario, analítica e integraciones de mayor complejidad.

La prioridad se puede ajustar después de importar y reconciliar el catálogo original y los contratos v4. No implementar una segunda versión de una capacidad ya cubierta por los paquetes canónicos.

## 3. Agentes especializados

Todos los agentes son servicios delimitados con identidad, política y evaluación, no usuarios privilegiados de la base de datos.

| Agente | Entrada | Resultado | Autonomía inicial |
|---|---|---|---|
| Intake | Archivo y metadatos | Tipo, entidad probable, duplicado y ruta | Automatizar validación técnica; no aceptar por sí solo |
| Document AI | Archivo revisado en proveedor del cliente (fuera de Accountant OS) | Campos extraídos con evidencia que registra el contador | No se activa mientras no exista una ruta autorizada de procesamiento de contenido |
| Completeness | Obligaciones y expediente | Lista de faltantes y responsable | Crear recordatorios; no declarar cumplimiento |
| CFDI verifier | XML, catálogos y fuente autorizada | Validaciones y diferencias | Automatizar checks determinísticos; excepción a revisión |
| Classification | Operación, política y antecedentes aprobados | Cuenta y tratamiento sugeridos | Proponer asiento; no contabilizar |
| Reconciliation | Banco, pagos, CFDI y mayor | Matches, diferencias y evidencia | Auto-match solo sobre reglas exactas y reversibles |
| Close controller | Checklist y balances | Bloqueos, variaciones y tareas | Puede preparar cierre; no aprobarlo |
| Regulatory monitor | Fuentes oficiales y reglas | Cambio detectado, diff y pruebas requeridas | Detectar y proponer; no activar regla fiscal sin aprobación |
| Reporting | Datos aprobados | Narrativa, ratios y escenarios | Preparar explicaciones; no modificar datos contables |

### Niveles de autorización

- **A0 — lectura:** buscar, resumir y explicar datos permitidos.
- **A1 — propuesta:** clasificar, extraer o preparar borradores sin escribir resultados oficiales.
- **A2 — acción reversible:** crear tareas, recordatorios y relaciones idempotentes con registro.
- **A3 — operación profesional:** contabilizar, cerrar o cambiar tratamiento solo tras aprobación humana autorizada y validaciones determinísticas.
- **A4 — actos externos críticos:** firmar, presentar, cancelar, timbrar, dispersar o transferir. Fuera de la autonomía inicial; requiere autorización humana explícita, credenciales protegidas y controles separados.

El sistema debe registrar agente, versión, modelo, prompt/política versionada, inputs referenciados, outputs, confianza, decisión humana y resultado. No almacenar secretos o credenciales de acceso dentro del contexto de un agente.

## 4. Arquitectura lógica

    Portal despacho / Portal empresa
                |
        OIDC + API Gateway
                |
        Tenant & Policy Context
                |
      Domain APIs / Use Cases
        |        |         |
    Workflow   Rules     Agent Runtime
        |        |         |
      Outbox   Versioned   Scoped tool
        |       rules      permissions
        |        |          |
     PostgreSQL / Evidence / Audit
        |
    Customer-managed document provider (URL reference only; no file transfer)
        |
    External adapters: SAT, PAC, banks, payroll, accounting exports

### Capas y responsabilidades

1. **Experiencia:** portal de despacho, portal empresarial y workbench de revisión.
2. **Identidad:** identidad OIDC; membresía y permisos comprobados en servidor.
3. **Dominio:** servicios para documentos, obligaciones, operaciones y asientos.
4. **Workflow:** estados, tareas, deadlines, reintentos y outbox.
5. **Reglas:** versiones con fecha de vigencia, fuente, jurisdicción y aprobador.
6. **Agentes:** invocan herramientas de dominio autorizadas; nunca acceden directamente a credenciales o tablas generales.
7. **Datos:** PostgreSQL con claves foráneas, restricciones, RLS, idempotencia y auditoría.
8. **Documentos:** referencia a contenido gestionado por el cliente; no se transfiere, descarga ni almacena el archivo.
9. **Integraciones:** adaptadores independientes; cada proveedor tiene contrato, scopes y health checks.
10. **Observabilidad:** métricas, tracing, logs estructurados, alertas y evidencia de decisiones.

### Servicios y componentes que se pueden reutilizar

- Cloudflare Worker API actual.
- OIDC/JWKS y contexto multiempresa existentes.
- PostgreSQL y migraciones actuales.
- RLS, auditoría append-only, idempotencia y outbox.
- M27 Continuous Update Intelligence.
- M28 Day Zero / ciclo de negocio.

La reutilización depende de validar sus contratos y pruebas. El portal, procesamiento documental completo, integración SAT y flujos contables siguen siendo trabajo pendiente.

## 5. Modelo de datos de referencia

Entidades centrales propuestas para validar contra el diccionario canónico v4:

- Workspace, Tenant, Organization, LegalEntity, Branch.
- User, Membership, Role, Permission, ServiceIdentity.
- Consent, ProcessingPurpose, RetentionPolicy.
- Document, DocumentVersion, DocumentSource, DocumentHash, Extraction, FieldEvidence.
- Obligation, Deadline, FilingPeriod, RegulatorySource, RuleVersion.
- Counterparty, CFDI, Invoice, Payment, BankAccount, BankTransaction.
- Account, JournalEntry, JournalLine, AccountingPeriod.
- Reconciliation, MatchCandidate, Exception, ReviewTask.
- Approval, AgentRun, ToolExecution, AuditEvent, OutboxEvent.
- IntegrationConnection, WebhookDelivery, DataExport, RestoreRecord.

### Invariantes

- Toda entidad operativa tiene tenant y legal entity explícitos.
- No existe lectura o escritura cruzada entre tenants.
- Las líneas de un asiento balanceado cumplen débito = crédito.
- Una operación externa tiene idempotency key y estado verificable.
- Un documento conserva hash, versiones, procedencia y estado de revisión.
- Una regla aplicada conserva versión, vigencia y fuente.
- Un periodo cerrado no se modifica silenciosamente; ajustes y reaperturas dejan evidencia.
- Toda aprobación se liga a una persona y a un permiso efectivo.
- Un agente no amplía su propio ámbito de autorización.

## 6. Contratos e integraciones

| Integración | Caso de uso | Modo de inicio | Regla |
|---|---|---|---|
| SAT / CFDI | Validar XML, UUID, emisor/receptor y catálogos | Lectura de XML y fuentes/servicios autorizados | No asumir API abierta ni automatizar accesos con credenciales del contribuyente |
| PAC | Timbrado y cancelación | Solo proveedor autorizado, en fase posterior | Requiere aprobación y credenciales aisladas |
| Bancos | Movimientos y conciliación | CSV/carga manual, después agregador autorizado | No guardar credenciales bancarias |
| Nómina | Recibir recibos y asientos | Export/import, luego API autorizada | Aprobación profesional y segregación |
| IMSS / INFONAVIT | Obligaciones y expedientes | Checklist y evidencia; integración por validar | No afirmar cumplimiento automático |
| Contabilidad existente | Exportar pólizas, catálogos y balanzas | CSV/XML/API según proveedor | Mapeo y conciliación antes de importar |
| Correo / mensajería | Notificaciones y recepción aprobada | Links firmados o canal autorizado | No enviar adjuntos sensibles sin política |

### Contrato de adaptador

Cada adaptador debe declarar:
- proveedor, entorno y versión;
- scopes y entidad legal autorizada;
- límites de tasa, timeout y reintento;
- idempotencia y manejo de duplicados;
- formato de entrada/salida y schema version;
- evidencia, logs, errores y conciliación;
- procedimiento de revocación y desconexión.

## 7. Seguridad, privacidad y recuperación

No introducir expedientes reales hasta tener:
- Repositorios de origen del cliente con permisos restringidos y política de acceso aprobada.
- Reglas de no-descarga, no-publicación de enlaces y exposición mínima de URL en auditoría.
- Pruebas positivas y negativas de RLS por tenant.
- Rotación de secretos y permisos mínimos.
- TLS, cifrado en reposo, control de llaves y backups documentados.
- Retención, acceso, exportación y eliminación conforme a contrato y ley.
- Restore drill medido y validado.
- Revisión de seguridad y pentest.
- Auditoría de cada decisión del agente.
- Procedimiento para incidente, revocación y continuidad.

La ley mexicana de datos personales cambió en 2025. El producto requiere revisión legal del texto vigente, roles de responsable/encargado, avisos, contratos, derechos de titulares, transferencias y medidas de seguridad. Referencia: https://www.diputados.gob.mx/LeyesBiblio/pdf/LFPDPPP.pdf

## 8. Decisiones que no puede tomar la IA por sí sola

- Interpretación legal o fiscal definitiva.
- Alta o cambio de régimen.
- Presentación de declaración o documento firmado.
- Timbrado, cancelación o sustitución de comprobantes.
- Transferencia o dispersión de dinero.
- Aprobación de nómina.
- Cierre oficial del periodo.
- Cambios de catálogo o política contable con efecto retroactivo.
- Eliminación de evidencia legalmente retenible.

## 9. Criterios de aceptación por capacidad

Cada capacidad solo se considera lista cuando dispone de:
1. contrato API/schema versionado;
2. migración y rollback/forward policy;
3. autorización por tenant, rol y entidad;
4. pruebas de reglas de negocio y casos negativos;
5. auditoría y evidencia;
6. pruebas E2E del flujo;
7. monitoreo y manejo de fallos;
8. documentación operativa;
9. aprobación de contador responsable cuando afecte resultados contables o fiscales.

Una pantalla terminada o un workflow verde no bastan para dar un módulo por terminado.
