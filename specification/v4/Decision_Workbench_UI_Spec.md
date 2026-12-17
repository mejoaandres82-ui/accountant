# NODALTRA Decision Workbench — interfaz profesional y contrato de decisión

**Versión:** 1.0.0-draft  
**Estado:** especificación funcional; no implementada.  
**Propósito:** automatizar el trabajo rutinario y reservar al contador/responsable autorizado las decisiones materiales, ambiguas, excepcionales o legalmente reservadas, presentándole la información necesaria para decidir con fundamento.

## 1. Principio de diseño

La interfaz no debe convertirse en otra bandeja de tareas administrativas. Debe mostrar únicamente asuntos que requieren juicio, autoridad o resolución de una excepción. La plataforma debe resolver automáticamente los casos rutinarios bajo reglas vigentes, aprobadas, probadas y configuradas por entidad.

**Secuencia:** automatización → validaciones → decisión humana cuando sea necesaria → ejecución controlada → verificación posterior.

La IA puede resumir, comparar, preparar escenarios y sugerir una alternativa. No puede conferir facultades, firmar dictámenes, autorizar un pago ni convertir una hipótesis en un hecho verificado.

## 2. Navegación global

La aplicación web se organiza en una navegación lateral persistente y una cabecera contextual:

- Organización / despacho.
- Entidad legal activa.
- Periodo contable/fiscal.
- Bandeja universal de excepciones.
- Decision Workbench.
- Operaciones en curso.
- Documentos y solicitudes pendientes.
- Cierres y reportes.
- Reglas y configuraciones, disponibles según el rol.

El contexto de entidad y periodo debe ser visible durante toda la navegación. Nunca se debe confiar en el `organization_id` enviado por el navegador: lo deriva el gateway de la identidad autenticada.

## 3. Pantalla A — Control Center

### Indicadores superiores

- Procesos automáticos completados.
- Operaciones bloqueadas/review.
- Decisiones profesionales pendientes.
- Documentos faltantes y su responsable.
- Declaraciones y obligaciones próximas.
- Pagos pendientes de autorización/confirmación.
- Estado del cierre mensual.

### Bandejas

1. **Requiere decisión:** casos con gate humano.
2. **Requiere dato:** solicitudes abiertas asignadas a contribuyente/proveedor/empleado/departamento.
3. **Excepción:** fallos de checkpoint, conciliación o integración.
4. **En ejecución:** operaciones aprobadas que aún no terminan.
5. **Vencimientos:** obligaciones y SLA próximos.

Cada indicador se obtiene de las fuentes operativas. No se captura manualmente como un número de dashboard.

## 4. Pantalla B — Decision Inbox

Filtros:

- entidad y periodo;
- dominio (contable, fiscal, nómina, tesorería, presupuesto, auditoría, normativo);
- clase y severidad;
- materialidad / exposición;
- fecha límite;
- estado;
- propietario;
- dependencia o bloqueo.

Columnas: prioridad, pregunta, entidad, periodo, exposición cuantificada, motivo de escalamiento, propietario, edad del caso, fecha límite y estado.

La prioridad considera severidad, vencimiento, materialidad configurada, riesgo y dependencia; no depende exclusivamente del importe.

## 5. Pantalla C — Decision Dossier

Diseño de tres paneles:

### Panel izquierdo: contexto

- entidad, periodo y operación;
- propietario y responsables;
- motivo por el que el motor no pudo continuar automáticamente;
- estado del workflow y decisiones previas;
- importe y exposición potencial.

### Panel central: expediente verificable

Pestañas obligatorias:

1. **Resumen:** pregunta concreta y qué decisión se necesita.
2. **Hechos:** hecho, valor, unidad, fuente, fecha efectiva y resultado de validación.
3. **Evidencia:** archivos originales, versiones, hashes y relaciones.
4. **Normativa:** autoridad, título, artículo/regla/sección, URL, publicación, vigencia, jurisdicción, versión y estado de verificación.
5. **Controles:** checkpoints, pruebas, resultados y bloqueos.
6. **Impacto:** balance, resultados, impuestos, caja, presupuesto, auxiliares y periodos afectados.
7. **Alternativas:** alternativas válidas, prerrequisitos, resultados y riesgos.
8. **Recomendación IA:** opinión no vinculante, supuestos, fuentes y limitaciones.
9. **Historial:** comentarios, solicitudes, cambios de snapshot, responsables y acciones.

Cada dato sustantivo debe mostrar de dónde proviene. Los datos desconocidos o no verificados se distinguen de los hechos confirmados. No se rellenan huecos con inferencias de IA.

### Panel derecho: autoridad y acciones

Muestra:

- rol requerido;
- facultades y límites;
- política de aprobación y versión;
- segregación de funciones;
- aprobadores requeridos;
- conflictos de interés/autoaprobación;
- acciones disponibles.

Acciones posibles: `approve`, `reject`, `request_information`, `return_for_correction`, `defer`, `escalate`, `select_alternative`.

Toda acción de decisión exige fundamento. Las acciones no autorizadas no se muestran o quedan deshabilitadas con la explicación de la política.

## 6. Tipos de decisión que deben llegar al contador

- Tratamiento contable no rutinario.
- Reconocimiento de ingresos con hechos o contratos ambiguos.
- Provisiones o estimaciones materiales.
- Deterioro, baja o vida útil de activos de importe material.
- Tratamiento fiscal incierto o con alternativas razonables.
- Diferencias relevantes entre información contable, CFDI, banco y pago.
- Ajustes de cierre que alteren materialmente estados financieros.
- Override de control que la política permita expresamente.
- Reglas contables/fiscales nuevas o modificadas.
- Declaraciones, dictámenes, opiniones o actos cuya firma/aprobación corresponda a una persona facultada.
- Liberaciones de pagos bajo doble autorización.

No deben escalarse rutinariamente facturas legibles con campos completos y tratamiento ya aprobado, conciliaciones exactas ni cálculos deterministas sin discrepancia; esos procesos se automatizan bajo políticas aprobadas.

## 7. Contrato de decisión

Campos obligatorios del paquete:

- `decision_case_id`, `organization_id`, `legal_entity_id`, `source_transaction_id`, `source_exception_id`, `period_id`;
- `decision_type`, `question`, `summary`, `priority`, `status`, `due_at`, `decision_owner_id`;
- `facts[]` con fuente/fecha/validación;
- `evidence_refs[]` con versión/hash/función;
- `rule_refs[]` con autoridad/localizador/vigencia;
- `checkpoint_refs[]` con estado/severidad/ID de prueba;
- `impact_snapshot`;
- `alternatives[]` con prerrequisitos, impactos y riesgos;
- `assumptions[]` y `unknowns[]`;
- `ai_suggestion`, `ai_model_version`, `prompt_version`;
- `required_authority[]`, `approval_chain[]`;
- `snapshot_hash`, `decision_reason`, `decided_by`, `decided_at`.

## 8. Snapshot y estado obsoleto

El `snapshot_hash` se calcula sobre datos de transacción, documentos/versiones, perfil, política contable, reglas vigentes, configuración, periodo, resultados de controles e impactos.

Si cualquier componente material cambia después de preparar la decisión, el paquete pasa a `stale`. La API devuelve `409 STALE_DECISION`; el contador debe revisar el expediente actualizado. Una decisión antigua no puede ejecutar efectos sobre una operación nueva.

## 9. Máquina de estados

`draft → awaiting_info → ready → in_review → decided → execution_pending → executed → post_check_passed → closed`.

Rutas laterales: `escalated`, `rejected`, `deferred`, `stale`, `canceled`.

Un caso `decided` no equivale a que la operación se haya contabilizado o pagado. La ejecución es un paso posterior, separado, condicionado a permisos y controles.

## 10. Criterios de aceptación de UI/API

- La bandeja solo incluye casos asignables al ámbito de acceso del usuario.
- No se presenta un caso `ready` si faltan hechos/evidencias/reglas obligatorias.
- Cada hecho material presenta su fuente.
- Una regla anticipada, derogada, fuera de vigencia o no verificada no se muestra como obligatoria.
- El snapshot cambiado invalida la decisión.
- El solicitante/preparador no puede autoaprobar cuando SoD lo prohíbe.
- `BLOCK` no se puede sobreescribir desde UI, API ni agente.
- Una decisión guarda fundamento, rol, política, snapshot, fuente y sello temporal.
- Una decisión no desencadena por sí sola pago, declaración o posting: lo hace el workflow después de volver a validar.
- El contador puede ver por qué el sistema automatizó un caso rutinario y qué reglas lo respaldaron.