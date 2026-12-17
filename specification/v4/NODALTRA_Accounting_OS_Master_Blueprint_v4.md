# NODALTRA Accounting OS — Blueprint maestro integrado v4.0

**Versión:** 4.0.0-draft  
**Fecha de corte de diseño y verificación documental:** 17 de diciembre de 2026  
**Estado:** especificación técnica y funcional; **no implementada ni certificada en producción**.  
**Ámbito inicial:** México; perfiles separados para contabilidad privada, despachos multiempresa y sector público.

---

## 0. Propósito y compromiso de diseño

NODALTRA Accounting OS es una plataforma de operaciones financieras que captura información desde su origen, convierte hechos económicos en operaciones estructuradas, ejecuta procesos contables/administrativos, verifica cada etapa, conserva evidencia y eleva a una persona autorizada únicamente las decisiones materiales, ambiguas, excepcionales o reservadas.

El objetivo no es automatizar indiscriminadamente cada clic del contador. Es automatizar al máximo las tareas repetibles y basadas en reglas, eliminando la persecución de documentos y la captura redundante, mientras preserva la decisión profesional y la autoridad legal cuando corresponden.

**Promesa operativa:** toda operación debe ser explicable, trazable, verificable y reconciliable. Ninguna IA constituye por sí misma evidencia, autoridad ni fuente normativa.

### Qué incluye esta especificación

- Catálogo de 28 módulos con contratos funcionales y técnicos (M01-M28), incluyendo actualización continua M27 e inicialización desde día cero M28.
- 233 tareas del núcleo v3 + 35 tareas M28; 268 tareas en v4, cada una vinculada a módulo, entrada, automatización, salida, responsable, control, modo de automatización, interfaz y prueba.
- 184 controles del núcleo v3 + 31 controles M28; 215 controles en v4, con causa raíz, prevención, detección, corrección, responsable, severidad y evidencia.
- Modelo de datos de 145 tablas y 1,858 columnas en 31 esquemas; el diccionario también registra restricciones, relaciones y claves.
- Migraciones SQL de fundación y posting controlado.
- 98 rutas OpenAPI y 94 tipos de eventos.
- Decision Workbench para decisiones profesionales relevantes.
- Gobierno de fuentes normativas y reglas internas versionadas.
- 533 escenarios de aceptación: 258 E2E, 261 INTEGRATION y 14 negative_security, con trazabilidad a tareas/controles.
- Arquitectura de despliegue, roles, permisos, controles de seguridad y gates de release.

## 1. Decisiones arquitectónicas no negociables

1. **Una sola fuente transaccional de verdad:** PostgreSQL es autoridad para operaciones y libro mayor; archivos originales viven en almacenamiento de objetos y se referencian por ID/hash.
2. **Separar hecho, evidencia, operación y asiento:** recibir una factura no equivale a demostrar recepción, reconocimiento, pago ni contabilización.
3. **Captura en el origen:** contribuyentes, clientes, empleados, proveedores y departamentos entregan datos directamente por portal/PWA, QR, fotografía, XML, PDF, plantilla o integración.
4. **Preguntar una vez y reutilizar:** los perfiles tienen procedencia, vigencia, consentimiento y versiones; una modificación no sobrescribe el historial.
5. **Validar antes de contabilizar:** los checkpoints son puertas ejecutables, no advertencias decorativas.
6. **IA subordinada a reglas y permisos:** la IA extrae, clasifica, explica y propone; reglas deterministas calculan y validan; workflows autorizan; servicios transaccionales registran.
7. **Libro mayor inmutable:** una póliza contabilizada no se edita; se corrige con reversa/ajuste trazable.
8. **Idempotencia de extremo a extremo:** mensajes duplicados, reintentos y eventos repetidos no crean efectos financieros dobles.
9. **Versionado temporal:** cada operación conserva las reglas, configuración, catálogos, tasas y modelos usados en su fecha efectiva.
10. **Separación de funciones:** solicitante, preparador, aprobador, ejecutor de pago y auditor se separan según riesgo y normativa.
11. **Perfiles normativos aislados:** contabilidad privada, despachos y contabilidad gubernamental comparten infraestructura, no reglas incompatibles.
12. **Exportabilidad y propiedad del cliente:** no usar bloqueo de datos como mecanismo de retención.

## 2. Arquitectura lógica integrada

NODALTRA se organiza en cuatro planos coordinados y un núcleo transaccional:

- **Input Plane:** identidades, perfiles, captura guiada, documentos, solicitudes de información, importaciones e integraciones.
- **Execution Plane:** eventos económicos, operaciones, workflows, compras, ventas, gastos, tesorería, contabilidad, fiscal, nómina, inventarios, activos y presupuestos.
- **Control Plane:** reglas, checkpoints, permisos, segregación, materialidad, aprobaciones, conciliaciones, excepciones y auditoría continua.
- **Intelligence Plane:** extracción documental, clasificación, anomalías, análisis, escenarios, pronósticos, búsqueda y explicaciones.
- **Economic Operations Core:** entidades, eventos, transacciones, evidencia, submayores, libro mayor, decisiones y trazabilidad.

```mermaid
flowchart TB
  P[Contribuyente / empleado / proveedor / departamento] --> IN[NODALTRA Input Network]
  EXT[SAT / bancos / IMSS / ERP / POS / RRHH] --> IG[Integration Gateway]
  IN --> DOC[Document & Evidence Intelligence]
  IG --> NORM[Normalización e idempotencia]
  DOC --> EOC[Economic Operations Core]
  NORM --> EOC
  EOC --> RULE[Regulatory + Internal Rules Engine]
  RULE --> CP[Checkpoint Engine]
  CP --> DEC{¿Completo, válido y dentro de política?}
  DEC -->|No| REQ[Data Request / Exception Manager]
  REQ --> P
  DEC -->|Sí| WF[Workflow & Approval Engine]
  WF --> EXEC[Accounting & Domain Execution]
  EXEC --> REC[Reconciliation & Close]
  REC --> AUD[Audit / Reporting / Evidence Archive]
  AI[AI Intelligence] <--> DOC
  AI <--> RULE
  AI <--> DEC
```

### Fronteras de confianza

- El navegador nunca determina el `organization_id` efectivo: se deriva de identidad y membresía verificada en backend.
- Los participantes externos solo acceden a sus formularios, documentos y solicitudes autorizadas.
- Los agentes IA no acceden directamente a SQL ni poseen permisos de aprobación o liberación de pagos.
- Los conectores externos no escriben directamente en el libro mayor; producen eventos normalizados que atraviesan reglas y checkpoints.
- Los servicios de posting tienen permisos explícitos y segregados de la API general.

## 3. Catálogo canónico de módulos

Los IDs de esta tabla son los IDs canónicos de v2. No deben mezclarse con numeraciones de borradores anteriores.

| ID | Módulo | Dominio | Responsabilidad | Dependencias del contrato |
|---|---|---|---|---|
| M01 | Entity & Accounting Configuration | Core | Legal entities, profiles, accounting/tax setup, periods, currencies, dimensions | Master data; governance; workflow |
| M02 | Master Data Management | Core | Counterparties, employees, items, accounts and reference catalogs | Identity; intake; operations |
| M03 | Participant Identity & Access | Input | Contributor identity, memberships, scoped roles and MFA | Organization; privacy; workflow |
| M04 | Dynamic Intake & Forms | Input | Forms, required fields, prefill and data provenance | M03; documents; operations |
| M05 | Document Intelligence & Evidence | Input | Upload, malware check, hash, OCR/XML, classification and relations | M04; master data; event core |
| M06 | Data Request & Follow-up | Input | Missing data, ownership, reminders and escalation | M04; workflow; participants |
| M07 | Economic Operations Core | Core | Economic event, transaction, lifecycle and evidence graph | All execution modules |
| M08 | Workflow & Approval Engine | Execution/Control | Tasks, approval policies, SoD and durable states | Core; controls; identity |
| M09 | Revenue-to-Cash | Execution | Sales, invoices, revenue recognition, receivables and collection | Core; tax; GL; treasury |
| M10 | Procure-to-Pay | Execution | Request, quote, PO, receipt, invoice match and payment request | Core; budget; AP; treasury; GL |
| M11 | Expense & Reimbursement | Execution | Business purpose, policy, receipt, travel and reimbursement | Input; AP; tax; payroll/treasury |
| M12 | Accounts Receivable & Payable | Execution | Open items, ageing, allocation and statements | GL; sales; procurement; treasury |
| M13 | Treasury & Banking | Execution | Bank feeds, payment orders, cash forecast and reconciliation | AP/AR; GL; workflow |
| M14 | General Ledger & Accounting | Core | Journal proposal/posting, ledgers, trial balance and adjustment | All operational subledgers |
| M15 | Tax Compliance & Determination | Compliance | CFDI status, tax base, calculation, declaration and payment follow-up | Regulatory engine; GL; treasury |
| M16 | Payroll & Social Security | Compliance | Employees, incidents, gross-to-net, CFDI, IMSS and INFONAVIT | Input; GL; tax; treasury |
| M17 | Inventory & Cost Accounting | Execution | Stock ledger, receiving, issues, valuation, waste and costing | Procurement; sales; GL; assets |
| M18 | Fixed Assets & Depreciation | Execution | Asset register, componentization, depreciation and disposal | Procurement; GL; tax |
| M19 | Budget & Financial Planning | Finance | Budget versions, commitments, forecast and variance | Core; procurement; GL; government profile |
| M20 | Reporting & Analytics | Finance | Financial statements, management reports and variance | GL; subledgers; close |
| M21 | Audit & Continuous Controls | Control | Control monitoring, testing, findings and remediation | All modules |
| M22 | Period Close & Consolidation | Finance/Control | Month/year close, cut-off, consolidation and lock | All modules; decision workbench |
| M23 | Accounting Practice Management | Vertical | Multi-client portfolio, jobs, review, fees and calendar | Tenant; entity; close; input |
| M24 | Government Accounting Profile | Vertical | LGCG/CONAC chart, budget moments, classifiers and reporting | Core; budget; GL; rules |
| M25 | Decision Workbench | Cross-cutting | Materiality, evidence, rule rationale, scenarios, approvals and audit | Core; controls; rules; all domains |
| M26 | Regulatory & Policy Governance | Cross-cutting | Authority registry, source mapping, rule lifecycle and test approvals | All modules |

Los contratos operativos completos están en `contracts/module-contracts.yaml` y su esquema en `contracts/module-contract.schema.json`. Cada contrato define propósito, entradas, salidas, dependencias, invariantes, checkpoints, gates humanos, APIs/eventos, pruebas, versión y estado `SPECIFIED_NOT_IMPLEMENTED`.

## 4. Catálogo exhaustivo del trabajo contable

El inventario de `task_catalog.csv` contiene **268 tareas en v4**: 233 tareas base y 35 tareas de M28. No se limita a “contabilizar” o “hacer impuestos”: incluye configuración, recepción documental, captura, pedir faltantes, clasificar, conciliar, calcular, autorizar, presentar, revisar y cerrar.

Cada tarea tiene estos campos de especificación:

- `task_id`, `domain`, `module_id`.
- `trigger_input`: evento o dato que inicia la tarea.
- `automation`: mecanismo automatizado propuesto.
- `output`: resultado exigido.
- `control_ids`: controles aplicables.
- `responsible_role`: dueño operativo.
- `automation_mode`: grado de automatización.
- `human_decision_gate`: criterio para escalar al contador/persona autorizada.
- `primary_interface`, `trigger_frequency` y `lineage_requirement`.
- `acceptance_test_id`: prueba que debe demostrar la tarea.

### Política de automatización

| Modo | Tareas | Interpretación |
|---|---:|---|
| `AUTOMATED_WITH_EXCEPTION_REVIEW` | 101 | Se ejecuta automáticamente bajo reglas aprobadas; una excepción detiene o eleva el caso. |
| `AUTOMATED_OR_GUIDED_CAPTURE` | 85 | Captura directa o asistida; la persona entrega contexto/datos y el sistema valida. |
| `HUMAN_DECISION_GATE` | 17 | Requiere juicio, facultad o autorización humana definida. |

La cifra no significa que todas las tareas estén implementadas. Es una clasificación objetivo de diseño. El detalle por tarea y sus IDs está en `task_catalog.csv`; la trazabilidad consolidada está en `task_control_test_traceability.csv`.

### Pathways integrales obligatorios

1. Alta de entidad y parámetros: documentación legal/fiscal → perfil → catálogo/políticas → roles → periodos → saldos de apertura → pruebas de configuración.
2. Captura directa: invitación/QR → identidad/membresía → perfil existente → formulario adaptativo → foto/XML/PDF/API → extracción → validación → dato faltante o paquete de evidencia aceptado.
3. Procure-to-Pay: requisición → presupuesto → proveedor → cotizaciones/contrato → orden → recepción → CFDI → three-way match → cuenta por pagar → póliza → autorización → pago → banco → conciliación → expediente.
4. Revenue-to-Cash: pedido/servicio → entrega/aceptación → reconocimiento conforme a política → CFDI → cuenta por cobrar → cobro → aplicación → banco → conciliación → impuestos y mayor.
5. Gastos/reembolsos: solicitud/anticipo → política → comprobante → motivo/centro de costo/proyecto → revisión fiscal y contable → aprobación → reembolso/pago → póliza → conciliación.
6. Nómina: alta y contrato → vigencia salarial → incidencias → validación → cálculo bruto-neto → ISR/prestaciones/cuotas → revisión → CFDI → dispersión → conciliación → póliza → obligaciones.
7. Fiscal: perfil y obligaciones → CFDI/metadata → cancelaciones/sustituciones/complementos → bases → reglas vigentes → cálculos → conciliaciones → papel de trabajo → decisión/aprobación → presentación por canal autorizado → acuse → pago → cierre de obligación.
8. Tesorería: feed/archivo bancario → normalización → deduplicación → clasificación de movimiento → match con cobro/pago → casos no identificados → conciliación → asiento autorizado.
9. Inventario/costos: recepción → movimiento de stock → lote/unidad/ubicación → consumo/venta/merma → valuación → costo → conciliación con mayor.
10. Activos: adquisición → clasificación → capitalización conforme a política → ficha y ubicación → depreciación/deterioro → movimiento/baja → conciliación.
11. Presupuesto: versión aprobada → asignación → solicitud → disponibilidad → compromiso → devengado/ejercido/pagado según perfil → reporte de desviación.
12. Cierre mensual/anual: integridad de insumos → auxiliares → conciliaciones → estimaciones/ajustes → balanza → estados → fiscal → hallazgos → aprobación → bloqueo → apertura siguiente periodo.
13. Auditoría y remediación: control → evidencia → hallazgo → causa raíz → responsable → acción → re-ejecución → verificador independiente → cierre.
14. Gobierno de reglas: fuente oficial/licenciada/interna → captura de cambio → análisis de impacto → regla propuesta → pruebas retro/históricas → revisión de especialista → aprobación → publicación versionada → monitoreo.

## 5. Input & Evidence Network: captura desde el origen

### Participantes

Contribuyentes/clientes, empleados, proveedores, compradores, almacén, responsables de departamento, administradores y contadores. Una persona puede tener varios roles, siempre con permisos y contexto explícitos.

### Canales

- PWA/web móvil con cámara y carga de XML/PDF/CSV/Excel.
- QR y enlaces de captura de acceso limitado.
- Formularios adaptativos por tipo de operación.
- Correo/WhatsApp/SMS solo como notificación/enlace; documentos sensibles se cargan en portal seguro.
- APIs de POS, ERP, RRHH, bancos y conectores oficiales autorizados.

### Reglas de experiencia

1. Prefill desde perfil vigente y fuentes autorizadas.
2. Preguntar solo datos faltantes según esquema, operación, entidad y regla.
3. Mostrar instrucciones comprensibles, ejemplo y causa de cada dato requerido.
4. Validar formato, identidad, duplicado, consistencia, vigencia y evidencia.
5. Almacenar procedencia y nivel de verificación por campo.
6. Mantener versiones de perfiles; no sobrescribir históricos.
7. Asignar cada faltante a un dueño explícito, con SLA, recordatorio y escalamiento.
8. No considerar “completo” un expediente solo porque todos los campos estén llenos: también exige calidad y evidencia apropiadas.

### Data Request Engine

`missing_requirement` → `request` → `recipient` → `secure_link` → `submission` → `validation` → `accepted/rejected` → `workflow_resume`. El contador no persigue documentos rutinarios. Una solicitud no respondida se escala al dueño de información, no se convierte silenciosamente en una aprobación.

## 6. Decision Workbench — interfaz de decisiones profesionales

La Decision Workbench es la superficie de trabajo del contador, contralor, responsable fiscal, tesorería o auditor. Debe reducir la carga cognitiva y mostrar solo aquello que exige juicio, autoridad o resolución.

### Vistas

- **Control Center:** procesos automáticos, bloqueos, faltantes por dueño, obligaciones, cierres y pagos pendientes.
- **Decision Inbox:** entidad, periodo, prioridad, importe/exposición, motivo, fecha límite, dependencias, rol y estado.
- **Decision Dossier:** pregunta concreta, hechos verificados, datos desconocidos, documentos, fuentes/reglas con vigencia, checkpoints, efecto en balance/resultados/impuestos/flujo/presupuesto, alternativas soportadas, riesgos, recomendación IA no vinculante y autoridad necesaria.
- **Approval Panel:** facultad, límites, SoD, aprobadores, conflictos de identidad y secuencia.
- **Decision History:** historial inmutable, comentarios, snapshots, aprobaciones, ejecución y verificación.

### Decisiones que se elevan

- Tratamientos contables no rutinarios y reconocimiento de ingresos complejo.
- Provisiones, deterioros, estimaciones y vidas útiles materiales.
- Tratamiento fiscal ambiguo o discrepancia normativa.
- Declaraciones/presentaciones y actuaciones que requieran firma/facultad.
- Liberación de pagos de riesgo/materialidad definida.
- Cambios de política, regla o criterio.
- Cierre de periodo con asuntos materiales.
- Override permitido por política (nunca un bloqueo de seguridad o integridad).
- Hallazgos de auditoría y opiniones reservadas.

### Contrato de decisión

Toda decisión conserva `decision_case_id`, `snapshot_hash`, `transaction_id`, entidad/periodo, hechos/fuentes, evidencias, regla y versión, resultados CP, impacto, alternativas, recomendación marcada IA, rol/facultad, SoD, aprobaciones, motivo, actor y timestamps. Si cambia la evidencia, reglas, configuración o transacción material, el caso pasa a `STALE` y debe recalcularse. Un `BLOCK` inquebrantable no admite override.

**Acciones:** approve, reject, request_information, return_for_correction, defer, escalate, select_alternative. Toda acción exige motivo y autorización. El motor ejecuta después de la decisión y verifica el resultado; la decisión humana no escribe directamente en el mayor.

Ver `Decision_Workbench_Spec.md` y `Decision_Workbench_UI_Spec.md`.

## 7. Control Plane: checkpoints, riesgos y controles internos

El Checkpoint Engine emite `PASS`, `WARN`, `REVIEW`, `BLOCK` o `NOT_APPLICABLE`. Cada resultado guarda checkpoint, transacción, entidad, versión de regla/configuración, razón, observado/esperado, evidencias, actor/servicio, hora y `trace_id`.

### Checkpoints transversales

- CP-00 Contexto, tenant, entidad, permisos y configuración.
- CP-01 Integridad/seguridad del archivo o fuente.
- CP-02 Extracción y tipos de datos.
- CP-03 Autenticidad/estatus de la fuente.
- CP-04 Identidad y contraparte correcta.
- CP-05 Completitud de datos/evidencia.
- CP-06 Consistencia cross-system.
- CP-07 Tratamiento contable/fiscal/laboral/presupuestario.
- CP-08 Riesgo/materialidad.
- CP-09 autorización/segregación.
- CP-10 integridad de posting/ejecución.
- CP-11 conciliación.
- CP-12 cierre/audit trail.

Los módulos añaden sus controles específicos. El CSV `control_matrix.csv` incluye **215 controles en v4** (184 controles base y 31 de M28) con riesgo, causa raíz, prevención, detección, corrección, propietario, severidad, módulo y evidencia. No se permite cerrar un hallazgo solo cambiando su estado: necesita evidencia correctiva y verificación independiente cuando corresponda.

### Catálogo de errores prioritarios

- Documento/CFDI duplicado, cancelado, sustituido, mal formado o asignado a entidad equivocada.
- Proveedor/cliente/trabajador duplicado, RFC inconsistente o perfil vencido.
- XML/PDF divergente o extracción errónea.
- Factura sin orden/recepción, gasto sin motivo, compra no autorizada.
- Póliza desequilibrada, cuenta incorrecta, periodo cerrado, dimensión incompleta.
- Pago duplicado, beneficiario modificado, pago de estado desconocido, traspaso clasificado como ingreso.
- Aplicación equivocada de cobro/pago, saldos auxiliares fuera de mayor.
- Tasa/regla/tablas fiscales o laborales desactualizadas.
- Salario/incidencia/fecha mal aplicada, CFDI nómina distinto a dispersión.
- Inventario negativo, costo inconsistente, depreciación doble.
- Presupuesto sobrecomprometido o momentos contables mezclados.
- Dato cruzado entre tenants, acceso excesivo, aprobación propia.
- Decisión humana obsoleta, evento repetido, integración perdida, cierre incompleto.

La matriz integra controles preventivos, detectivos, correctivos, segregación, trazabilidad y test automatizado; los IDs de control se conectan a tareas y escenarios.

## 8. Modelo de datos y esquema relacional

El diccionario `schemas/data_dictionary.csv` define **145 tablas y 1,858 columnas**, además de filas de restricciones, repartidas en 31 esquemas. Es la referencia de campos/tipos y debe mantenerse sincronizado con migraciones.

### Dominios de datos

`tenancy`, `identity`, `config`, `master`, `intake`, `documents`, `operations`, `workflow`, `controls`, `sales`, `procurement`, `expenses`, `receivables`, `payables`, `treasury`, `accounting`, `tax`, `payroll`, `inventory`, `assets`, `budget`, `rules`, `decision`, `audit`, `reporting`, `integrations`, `practice`, `government`, `platform`.

### Reglas de modelado

- UUID para identidades técnicas; referencias de negocio únicas bajo el ámbito correcto.
- `organization_id` y `legal_entity_id` en tablas multi-tenant donde aplique.
- Foreign keys compuestas para evitar referencias entre organizaciones.
- `numeric/decimal` para dinero; no usar punto flotante binario.
- Importes funcionales y transaccionales separados; guardar moneda, tasa, origen y fecha de tipo de cambio cuando aplique.
- UTC para timestamps y fechas contables/fiscales explícitas por zona/entidad.
- `effective_from/effective_to` para vigencia de perfiles/reglas/parámetros.
- Hash SHA-256 y referencias para evidencia binaria.
- Idempotency key y correlation/trace ID para eventos y comandos.
- Estados tipados y transiciones validadas; evitar campos libres para control.
- Versionado y snapshot de datos relevantes para decisiones y posting.

### Esquemas y archivos

- Diccionario: `schemas/data_dictionary.csv`.
- DDL inicial: `migrations/0001_full_schema.sql`.
- Posting, aprobaciones y privilegios: `migrations/0002_controlled_posting_and_privileges.sql`.
- Matriz de perfiles DB: `deployment/privilege_profile_matrix.csv`.
- Guía RLS/deployment: `Database_Roles_and_Deployment.md`.

Las migraciones son un baseline de diseño. Deben ser revisadas por DBA, aplicadas primero en staging y probadas contra una instancia PostgreSQL real antes de producción. No se ha afirmado ejecución en esta entrega.

## 9. Libro mayor y reglas de posting

El posting debe ejecutarse como unidad atómica dentro de una transacción de base de datos.

```text
BEGIN
  validar actor y membership activo
  validar tenant / entidad / periodo abierto
  validar source transaction y snapshot
  validar política y versión de aprobación
  validar todos los checkpoints requeridos y frescos
  validar Decision Workbench si existe gate
  validar segregación y aprobadores requeridos
  validar cuenta, moneda, dimensiones y evidencia
  validar sum(debit_base) = sum(credit_base)
  validar idempotency key
  insertar journal entry + lines
  insertar audit event + transactional outbox
COMMIT
```

Si cualquier chequeo falla, rollback completo. Las pólizas posted son inmutables; se corrigen con reversa/ajuste relacionado. La función de posting no sustituye al motor de workflow: el servicio debe verificar pasos/roles/numero de aprobaciones según política, y la DB actúa como última barrera de integridad.

## 10. Contratos de APIs, eventos y errores

- `contracts/openapi.yaml`: **98 rutas** de API internas proyectadas.
- `contracts/event-types.yaml`: **58 tipos de eventos** registrados (validar el conteo exacto en el archivo si cambia el formato).
- `contracts/module-contracts.yaml`: 28 contratos versionados.
- `contracts/*.schema.json`: contratos de evento, error, tarea, control, checkpoint, fuente, regla, póliza, evento económico, aprobación, decisión y módulo.

### Contrato común

Toda API con efectos debe:

- autenticar y validar actor/membership/rol/entidad;
- derivar tenant/entidad de contexto verificado, no de body libre;
- aceptar `Idempotency-Key` cuando haya efecto repetible;
- aceptar/generar `correlation_id` y `trace_id`;
- validar esquema y límites;
- ejecutar autorizaciones/checkpoints;
- devolver estado y referencias, no exponer secretos;
- publicar eventos por transactional outbox después de commit;
- normalizar errores en `error-envelope.schema.json`.

### Errores tipados

`VALIDATION_ERROR`, `TENANT_SCOPE_DENIED`, `DUPLICATE_IDEMPOTENCY_KEY`, `SOURCE_NOT_VERIFIED`, `MISSING_EVIDENCE`, `STALE_PROFILE`, `RULE_NOT_APPLICABLE`, `RULE_NOT_ACTIVE`, `CHECKPOINT_BLOCKED`, `AUTHORITY_REQUIRED`, `SOD_CONFLICT`, `PERIOD_CLOSED`, `JOURNAL_UNBALANCED`, `EXTERNAL_PROVIDER_UNAVAILABLE`, `EXTERNAL_STATUS_UNKNOWN`, `STALE_DECISION`, `RECONCILIATION_MISMATCH`.

La API descrita es interna de NODALTRA. No implica que SAT/IMSS/bancos tengan una ruta idéntica. Cada adaptador externo usa únicamente interfaces oficiales/autorizadas o importación/exportación formal.

## 11. Regulatory & Policy Governance

Debe separarse expresamente:

1. **Regla externa obligatoria:** ley, reglamento, regla fiscal, estándar contable, disposición laboral o gubernamental aplicable.
2. **Regla técnica oficial:** esquema CFDI, catálogo, especificación, software oficial o servicio.
3. **Política interna:** autorización, límite, materialidad, proceso, evidencia o tolerancia definida por la organización.
4. **Parámetro operativo:** configuración por entidad/periodo.

Una política interna no se etiqueta como requisito legal. Una guía administrativa no se convierte automáticamente en ley. Una versión anticipada o noticia de cambio no se activa antes de publicación y vigencia confirmadas.

Cada regla ejecutable debe contener: ID, dominio/jurisdicción, fuente y localizador (artículo/regla/anexo/párrafo), publicación, inicio/fin de vigencia, alcance, condiciones, fórmula/validación, severidad, versión, casos de prueba, revisor fiscal/contable/legal, aprobadores y estado. Cambios de regla pasan por impacto → diff → pruebas históricas/sintéticas → revisión → aprobación → publicación → monitoreo.

### Jerarquía de decisión normativa

La autoridad se resuelve por jurisdicción, jerarquía, ámbito material y fecha efectiva. Ante conflicto, laguna, ambigüedad o ausencia de fuente autorizada, la regla no se ejecuta automáticamente: crea un caso de decisión. El motor conserva la fuente usada y el snapshot que produjo el cálculo.

### Fuentes registradas al corte de 16-12-2026

| ID | Autoridad | Fuente | Fecha localizada | Estado/precaución |
|---|---|---|---|---|
| SRC-001 | Cámara de Diputados / DOF | [Código Fiscal de la Federación](https://www.diputados.gob.mx/LeyesBiblio/pdf/CFF.pdf) | 2025-11-14 | verified_on_retrieval; recheck later DOF changes before activation |
| SRC-002 | SAT / DOF | [Resolución Miscelánea Fiscal 2026 y modificaciones publicadas](https://www.sat.gob.mx/minisitio/NormatividadRMFyRGCE/normatividad_rmf_rgce2026.html) | 2026-10-30 | verified_official_index; four modifications listed as published on retrieval |
| SRC-003 | SAT | [Formato de factura electrónica — Anexo 20 / CFDI 4.0](https://wwwmatnp.sat.gob.mx/consultas/35025/formato-de-factura-electronica-%28anexo-20%29) | 2026-12-16 | verified_official_service; exact annex package must be pinned by version |
| SRC-004 | SAT | [Consulta y recuperación de comprobantes](https://wwwmat.sat.gob.mx/consultas/42968/consulta-y-recuperacion-de-comprobantes-%28nuevo%29) | 2026-12-16 | verified_official_service |
| SRC-005 | CINIF | [Normas de Información Financiera 2026](https://cinif.org.mx/normatividad_NIF2026.php) | 2026-01-01 | verified_catalog; licensed text required |
| SRC-006 | Cámara de Diputados / DOF | [Ley General de Contabilidad Gubernamental](https://www.diputados.gob.mx/LeyesBiblio/pdf_mov/Ley_General_de_Contabilidad_Gubernamental.pdf) | 2025-07-16 | verified_on_retrieval; recheck subsequent DOF changes |
| SRC-007 | CONAC / DOF | [Normatividad vigente y Manual de Contabilidad Gubernamental](https://www.conac.gob.mx/es/CONAC/Normatividad_Vigente) | 2026-12-08 | verified_official_index; manual reform published DOF 08-12-2026 |
| SRC-008 | IMSS | [Sistema Único de Autodeterminación (SUA)](https://www.imss.gob.mx/patrones/sua/) | 2026-03-02 | verified_official_release |
| SRC-009 | Cámara de Diputados / DOF | [Ley Federal de Protección de Datos Personales en Posesión de los Particulares](https://www.diputados.gob.mx/LeyesBiblio/pdf/LFPDPPP.pdf) | 2025-03-20 | verified_new_law |
| SRC-010 | DOF | [Ley General de Protección de Datos Personales en Posesión de Sujetos Obligados](https://dof.gob.mx/index_113.php?day=20&month=03&year=2025) | 2025-03-20 | verified_DOF_publication |
| SRC-011 | Cámara de Diputados | [Ley Federal del Trabajo](https://www.diputados.gob.mx/LeyesBiblio/pdf/LFT.pdf) |  | needs_latest_version_check |
| SRC-012 | Cámara de Diputados | [Ley del Seguro Social](https://portalhcd.diputados.gob.mx/LeyesBiblio/PortalWeb/Leyes/Vigentes/MOV/Ley_del_Seguro_Social.pdf) |  | needs_latest_version_check |
| SRC-013 | Cámara de Diputados / INFONAVIT | [Ley del INFONAVIT y disposiciones aplicables](https://www.diputados.gob.mx/LeyesBiblio/pdf/Ley_del_Instituto_del_Fondo_Nacional_de_la_Vivienda_para_los_Trabajadores.pdf) |  | needs_latest_version_check |
| SRC-014 | SAT | [Datos requeridos para CFDI 4.0 de receptor](https://wwwmat.sat.gob.mx/consultas/35025/formato-de-factura-electronica-%28anexo-20%29) | 2026-12-16 | verified_official_guidance |

Precauciones de corte:

- El índice del SAT consultado lista RMF 2026 base y cuatro modificaciones con fechas publicadas hasta el 30-10-2026. Para cada regla debe localizarse el texto publicado en DOF, artículo/regla exactos y vigencia antes de activarla. <https://www.sat.gob.mx/minisitio/NormatividadRMFyRGCE/normatividad_rmf_rgce2026.html>
- La versión consolidada del CFF localizada indica reforma DOF 14-11-2025; esto no autoriza asumir que no hubo modificación posterior: se debe consultar DOF antes de activar cada regla. <https://www.diputados.gob.mx/LeyesBiblio/pdf/CFF.pdf>
- La edición NIF 2026 exige acceso/licencia al texto íntegro. La vigencia debe ser por norma individual; no se puede asignar la misma fecha de aplicación a todas las NIF. <https://cinif.org.mx/normatividad_NIF2026.php>
- CONAC registra actualización del Manual de Contabilidad Gubernamental publicada el 08-12-2026; el perfil público debe fijar capítulos, anexos, matrices y versión que aplique al ente. <https://www.conac.gob.mx/es/CONAC/Normatividad_Vigente>
- IMSS informa SUA 3.7.1 disponible desde 02-03-2026; fijar hash/versión ejecutable y verificar actualización posterior. <https://www.imss.gob.mx/patrones/sua/>
- Las leyes de protección de datos de particulares y sujetos obligados fueron publicadas el 20-03-2025; cada tipo de cliente debe seleccionar el régimen de privacidad correcto. <https://www.dof.gob.mx/index_113.php?day=20&month=03&year=2025>

El registro detallado con URL, vigencia, estado de verificación y notas se encuentra en `regulatory_sources.csv`. Las fuentes laborales, de seguridad social e INFONAVIT marcadas `needs_latest_version_check` no pueden generar cálculos productivos hasta completar el proceso formal de verificación.

## 12. Seguridad, privacidad y separación de funciones

Roles lógicos separados: schema owner, migrator, API runtime, worker runtime, posting executor, auditor read-only y reporting read-only. Usuarios finales no conectan a PostgreSQL.

- MFA y control de sesión.
- RBAC/ABAC por organización, entidad, módulo, dato y acción.
- RLS forzada como defensa adicional.
- Credenciales de runtime con privilegios mínimos, sin `BYPASSRLS`.
- Migraciones con principal distinto al runtime.
- Secretos y e.firma aislados en gestor seguro/HSM/KMS según entorno.
- Cifrado en tránsito y reposo; políticas de retención/borrado/hold.
- Logs sin PII innecesaria; datos sensibles referenciados de forma segura.
- Consentimiento/aviso, finalidad, proporcionalidad, derechos, transferencias y contrato responsable-encargado.
- Escaneo de archivos, protección contra malware y prompt injection.
- No usar datos de clientes para entrenamiento general sin autorización y base legal.
- Separación solicitante/preparador/aprobador/ejecutor/auditor.

## 13. Infraestructura propuesta

- Next.js/PWA en Vercel.
- Cloudflare Workers para API, auth gateway y servicios de dominio.
- PostgreSQL administrado como fuente transaccional; Hyperdrive cuando aplique para conexión/pooling desde Workers.
- Cloudflare R2 para evidencia original/versiones.
- Queues para tareas/eventos asíncronos, con deduplicación e idempotencia.
- Workflows para procesos durables, esperas y aprobaciones.
- Proveedor de identidad y gestor de secretos apropiados para producción.
- LLMs como servicios externos acotados por herramientas/esquemas; reglas/calculadora deterministas locales.
- Observabilidad, alertas, backup, PITR, recuperación y pruebas de restauración.

No se recomienda microservicios por agente desde el inicio. Un monolito modular con procesos asíncronos reduce complejidad; extraer servicios se justifica por escala, aislamiento o equipos independientes.

## 14. Pruebas, aceptación y salida a producción

La suite contiene **533 escenarios en v4**: 258 E2E, 261 INTEGRATION y 14 negative_security, incluidos tests por cada tarea/control y escenarios transversales. Se mantienen categorías unitarias/contrato/seguridad como suites a implementar y ejecutar en CI; no se debe afirmar que ya están ejecutadas.

### Gates bloqueantes

1. Contratos OpenAPI/YAML/JSON Schema válidos.
2. Tareas, controles, módulos y tests con referencias existentes.
3. Migraciones aplicadas correctamente en PostgreSQL staging.
4. RLS habilitada y FORCED en tablas multi-tenant aplicables.
5. Pruebas adversariales de dos tenants sin lectura/escritura cruzada.
6. Partida doble y consistencia multi-moneda.
7. Posting rechazado ante checkpoint requerido faltante/no PASS-WARN permitido, workflow incompleto, decisión stale, periodo cerrado, actor sin membership o SoD conflict.
8. Doble entrega/reintento no duplica efectos.
9. Estado bancario desconocido no se reporta como pago completado.
10. Declaración/acuse/pago con evidencia verificable.
11. Restauración de backup demostrada y RTO/RPO aprobados.
12. Revisiones firmadas por contabilidad, fiscal, legal, seguridad y DBA.

### Casos de prueba adversariales

CFDI cancelado/sustituido/duplicado; XML/PDF divergente; RFC/entidad incorrecta; cambio fraudulento de cuenta; factura/recepción parcial; pago repetido; evento concurrente; banco timeout; nómina con cambio retroactivo; regla aún no vigente; cambio normativo con impacto histórico; decisión obsoleta tras cambio de evidencia; cierre con auxiliar descuadrado; prompt injection en documento; acceso cross-tenant; restauración de evidencia y hashes.

## 15. Métricas de producto y valor para el cliente

- First-Time Completeness.
- Missing Evidence Rate.
- Follow-up Count por operación.
- Time to Complete Intake.
- Manual Data Entry Rate.
- Auto-Validation Rate.
- False Acceptance Rate.
- Rework Rate.
- Month-End Readiness.
- Horas de administración/persecución documental del contador.
- Tiempo de resolución de excepciones.
- Errores materiales detectados antes del posting.
- MRR/ARR, GRR/NRR, margen bruto, CAC payback y tiempo de implementación.

No afirmar porcentajes de ahorro/precisión hasta medirlos en clientes y comparar una línea base.

## 16. Estrategia de producto y empresa

La posición competitiva no es “otro software contable con IA”. La tesis es una capa de ejecución, captura y control financiero que conecta herramientas existentes, evita perseguir documentos, verifica rutas completas y entrega evidencia.

Entrada comercial propuesta: despachos contables con producto **Close & Control**, conectándose a sistemas existentes en lugar de exigir sustitución inmediata. Luego extender a empresas, hospitales, universidades y entidades públicas mediante perfiles/verticales.

Activos defensibles a construir: motor de operaciones, reglas aprobadas versionadas, pruebas regulatorias, grafo de evidencia, conectores normalizados, conocimiento vertical, métricas operativas y distribución de despachos/integradores.

Modelo de ingresos propuesto: suscripción por entidad/cartera y volumen, módulos premium, implementación productizada y contratos/API enterprise. Es una hipótesis de negocio que requiere validación comercial; no una valoración ni tracción demostrada.

## 17. Inventario de artefactos de ingeniería

| Artefacto | Ruta |
|---|---|
| Catálogo de módulos | `module_catalog.csv` |
| Catálogo de tareas | `task_catalog.csv` |
| Matriz de controles | `control_matrix.csv` |
| Trazabilidad tarea-control-test | `task_control_test_traceability.csv` |
| Diccionario de datos | `schemas/data_dictionary.csv` |
| Contratos de módulos | `contracts/module-contracts.yaml` |
| Contratos HTTP | `contracts/openapi.yaml` |
| Eventos | `contracts/event-types.yaml` |
| JSON Schemas | `contracts/*.schema.json` |
| Reglas y fuentes | `regulatory_sources.csv`, `contracts/ruleset-template.yaml`, `Regulatory_Rule_Governance.md` |
| Decision Workbench | `Decision_Workbench_Spec.md`, `Decision_Workbench_UI_Spec.md` |
| Contrato API/eventos | `API_Event_Contract_Guide.md`, `Module_Contracts_and_APIs.md` |
| Migración base | `migrations/0001_full_schema.sql` |
| Posting/privilegios controlados | `migrations/0002_controlled_posting_and_privileges.sql` |
| Matriz de aceptación | `tests/acceptance_scenarios.csv` |
| Roles y despliegue | `Database_Roles_and_Deployment.md`, `deployment/privilege_profile_matrix.csv` |
| Validación | `VALIDATION_REPORT.md` |

## 18. Estado honesto del entregable

**Especificado:** arquitectura, módulos, tareas, controles, datos, contratos, APIs, eventos, Decision Workbench, gobierno normativo, migraciones, tests y release gates.

**No implementado:** aplicación web, API desplegada, agentes conectados, conectores oficiales productivos, migraciones ejecutadas y pruebas E2E reales.

**No certificado:** cumplimiento fiscal/legal, seguridad, precisión de cálculos y operación productiva. Requieren validación profesional y pruebas con autoridades/versiones aplicables a cada cliente.

La especificación es una base para que ingeniería implemente sin inventar el alcance ni las reglas de negocio. No sustituye la revisión legal/contable de reglas que deban ponerse en producción.


# M27 — actualización continua de todo el ecosistema (v3.0)

La versión 3.0 incorpora un motor transversal que vigila los cambios de todo el ecosistema declarado para cada entidad: fuentes legales y fiscales, estándares, parámetros económicos, laborales y de seguridad social, jurisdicciones estatales/municipales, reglas sectoriales, conectores, APIs, proveedores, runtimes, dependencias, CVEs, modelos de IA, condiciones de privacidad y políticas internas. La definición detallada, ciclo de vida, niveles de autoridad, fechas de publicación/vigencia, pruebas, aprobaciones, canary, rollback y Freshness SLO se encuentra en `Continuous_Update_Intelligence.md`.

M27 complementa M26: M27 descubre y orquesta actualizaciones; M26 gobierna las fuentes y reglas ejecutables; M25 resuelve decisiones profesionales de alto impacto. La IA no activa por sí sola reglas legales, fiscales, contables, laborales o de nómina.

El registro de fuentes está en `updates/update_source_registry.csv`; el snapshot de referencia a 17-12-2026 en `updates/Current_Reference_Update_Snapshot_2026-12-17.md`; el esquema de datos se incorpora a `migrations/0003_continuous_update_intelligence.sql`; la interfaz está especificada en `Update_Control_Tower_UI_Spec.md`.


## 19. M28 — Business Lifecycle & Accounting Initialization

M28 cierra el hueco del alta contable desde el momento cero. Distingue dos recorridos que no deben mezclarse:

- **Greenfield:** entidad nueva, configuración desde el origen, primer evento económico, capital/aportaciones soportadas y baseline de apertura cero cuando nunca existió actividad.
- **Existing business / cutover:** migración de balanza, auxiliares y partidas abiertas, bancos, inventarios, activos, deuda, payroll, posiciones fiscales, equity y contratos; fecha de corte, snapshot de origen, deduplicación, reconciliación y aprobación independiente.

M28 añade 35 tareas atomizadas (TSK-234 a TSK-268), 31 controles (INIT-01 a INIT-31) y 86 escenarios de aceptación (35 por tarea, 31 por control y 20 E2E). Añade 21 tablas en el esquema `onboarding`, 10 rutas API y 20 eventos. Incluye matriz de obligaciones, registro de inscripciones externas y mapeo de flujos operativos.

### Gate de activación

Una entidad solo puede pasar a `ACTIVE` si:
- Identidad y autoridad están verificadas.
- RFC, perfil fiscal, actividad y obligaciones están configurados según el caso.
- Marco y libros contables han sido definidos/aprobados.
- Catálogo y mapping están completos.
- Fecha de corte y periodos no presentan solapamientos/huecos sin explicar.
- La balanza inicial cuadra y cada submayor concilia con su cuenta de control.
- Los bancos tienen evidencia y partidas conciliatorias explicadas.
- Inventario, activos, deudas, nómina, impuestos, equity y contratos están cargados cuando aplican.
- No existen cuentas puente o plugs sin justificación.
- Dry run/parallel run y pruebas críticas pasan.
- Aprobación independiente del dossier quedó registrada.

### Nuevas tablas

`onboarding_cases`, `accounting_books`, `accounting_templates`, `chart_account_mappings`, `migration_batches`, `opening_balance_batches`, `opening_balance_lines`, `opening_subledger_items`, `opening_bank_positions`, `opening_inventory_positions`, `opening_asset_positions`, `opening_debt_positions`, `opening_payroll_positions`, `opening_tax_positions`, `opening_equity_positions`, `opening_estimate_positions`, `migration_reconciliations`, `readiness_checks`.

La especificación detallada está en `Day_Zero_Business_Onboarding_and_Opening_Balances.md`, `Day_Zero_Readiness_Checklist.md` y `Migration_and_Cutover_Spec.md`.

**Límite:** M28 está especificado, no implementado. La migración SQL necesita ejecutarse en PostgreSQL staging y probarse con datos sintéticos y después con un cliente piloto autorizado.


### Topología de libros — precisión de alcance

No se asume que toda organización necesite libros legales separados para fiscalidad, gestión y presupuesto. El diseño configura un libro principal según el marco aplicable y auxiliares/vistas/libros adicionales solo cuando una norma, contrato, necesidad de reporte o política aprobada lo requiere. Las diferencias de base se concilian.

### Resultado day-zero

M28 solo activa la entidad después de validar también: (a) matriz de obligaciones por régimen/actividad/jurisdicción; (b) inscripciones, certificados y permisos externos aplicables; (c) inventario completo de canales que generan ingresos/egresos; (d) configuración de CFDI/cobro cuando corresponda; y (e) conectores con idempotencia, secuencias y totales de control. Véase `Day_Zero_Obligations_Registrations_and_Operating_Flows.md`.