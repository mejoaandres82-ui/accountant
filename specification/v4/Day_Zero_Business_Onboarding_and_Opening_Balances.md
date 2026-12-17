# M28 — Business Lifecycle & Accounting Initialization

## Objetivo
Habilitar una entidad para operar contablemente desde su primera transacción o migrar una entidad existente a NODALTRA sin perder saldos, detalle auxiliar, fechas, fuentes ni evidencia.

M28 coordina M01-M27. No sustituye la revisión legal, fiscal ni profesional ni realiza por sí mismo trámites reservados. Su salida es un **Day-Zero Readiness Dossier** y una entidad activa únicamente después de aprobar los gates.

## Dos vías que no deben mezclarse

### A. Greenfield — negocio nuevo

1. Identificar tipo de contribuyente, forma jurídica, representantes, jurisdicciones y actividad.
2. Recopilar documentos constitutivos, RFC/CSF, domicilio, representación y registros requeridos según el caso.
3. Definir actividad real, canales de ingresos, compras, inventario, empleados, activos, contratos, sucursales y monedas.
4. Elegir y documentar el marco contable y los libros: financiero, fiscal, gerencial y presupuestario cuando aplique.
5. Configurar catálogo de cuentas, dimensiones, periodos, políticas, reglas y matriz de autorizaciones.
6. Crear las cuentas bancarias/caja, perfiles de clientes/proveedores, productos, empleados, inventarios y activos que ya existan.
7. Registrar el capital, aportaciones, financiamiento y gastos de preoperación con su evidencia y clasificación profesional.
8. Si nunca hubo operaciones, establecer un baseline de apertura cero; no inventar saldos ni usar una cuenta puente para cuadrar.
9. Capturar los primeros hechos económicos como operaciones normales: aportación depositada, pago de notaría/servicios, compra, venta, nómina, etc.
10. Ejecutar un dry run y activar el primer periodo tras superar readiness.

La constitución legal de una persona moral, la inscripción fiscal y las acciones que exigen comparecencia o firma del representante no se dan por completadas por una IA. NODALTRA prepara, valida y controla el expediente; el representante o profesional autorizado realiza y firma el acto externo.

### B. Existing business — migración/cutover

1. Fijar fecha de corte y snapshot de solo lectura del sistema anterior.
2. Obtener catálogo de cuentas, balanza, mayor, auxiliares y políticas previas.
3. Mapear todas las cuentas y dimensiones al catálogo destino.
4. Importar partidas abiertas de AR y AP a nivel documento/tercero.
5. Importar saldos bancarios, estados y partidas conciliatorias pendientes.
6. Importar inventario físico por SKU/almacén/lote/UOM/costo.
7. Importar activos por activo, costo, depreciación acumulada, deterioro, vida útil restante y base fiscal.
8. Importar préstamos, intereses devengados, contratos y calendario de pagos.
9. Importar saldos laborales: salarios, antigüedad, prestaciones devengadas, retenciones y cuotas.
10. Importar saldos y atributos fiscales solo con declaraciones, acuses y evidencia.
11. Importar prepagados, devengos, provisiones, diferidos, arrendamientos y compromisos.
12. Archivar documentos y transacciones históricas conservando origen; no volver a contabilizar hechos ya reconocidos en periodos cerrados.
13. Conciliar cada submayor con sus cuentas de control y la balanza.
14. Comparar con estados financieros, declaraciones y estados bancarios de la entidad.
15. Ejecutar un periodo paralelo o dry run, resolver diferencias y aprobar cutover.
16. Postear el asiento de apertura mediante el mismo motor controlado de posting, con workflow y trazabilidad.
17. Bloquear el origen en la fecha de corte y procesar únicamente operaciones posteriores en NODALTRA.

## Topología de libros y bases

No se debe asumir que toda empresa necesita varios libros legales separados. La configuración define el libro contable principal y, cuando corresponda por norma, contrato o política aprobada, libros o vistas auxiliares de gestión, fiscalidad y presupuesto. Las diferencias entre la base financiera, la determinación fiscal y la gestión interna se concilian y explican; no se mezclan ni se presentan como si fueran el mismo registro.

## Schedules de apertura obligatorios cuando apliquen

- Balanza de comprobación y mayor.
- Bancos/caja y partidas en tránsito.
- Cuentas por cobrar por documento, cliente, fecha y saldo abierto.
- Cuentas por pagar por documento, proveedor, fecha y saldo abierto.
- Inventario por artículo, almacén, lote, cantidad, UOM y costo.
- Activos fijos por activo, costo, depreciación acumulada, deterioro, NBV, vida útil remanente y base fiscal.
- Deuda, capital, aportaciones y cuentas con socios.
- Nómina y pasivos laborales por trabajador.
- Impuestos por tipo y periodo, saldos a favor, pagos y atributos fiscales.
- Prepagados, devengos, provisiones, ingresos diferidos, arrendamientos y compromisos.

## Invariantes

1. Suma de débitos = suma de créditos en el lote y en el asiento.
2. Cada cuenta destino está activa y mapeada de forma inequívoca.
3. Los auxiliares concilian con cuentas de control.
4. Ningún saldo de apertura carece de fuente, fecha, moneda y responsable.
5. No se permite un "plug" automático en capital, resultados acumulados o suspense.
6. Los datos históricos preservan el sistema fuente, hash, periodo y línea original.
7. El corte no deja días superpuestos ni huecos sin explicar.
8. Los estados/CFDI/declaraciones del sistema fuente se conservan como evidencia.
9. Una aprobación independiente valida la apertura.
10. Las operaciones posteriores usan el mismo flujo de controles que cualquier otra operación.

## Obligaciones, registros y canales antes de operar

M28 crea una matriz de requisitos por persona/entidad, régimen, actividad, ubicación, sector y plantilla laboral. Cada requisito guarda fuente, versión, aplicabilidad, responsable, fecha, evidencia y razón de no aplicabilidad. Se registran de forma separada RFC, e.firma/CSD (solo metadata y referencia segura, nunca llaves privadas), registros patronales, obligaciones estatales, permisos, cuentas bancarias y procesadores de pago cuando correspondan. También se mapean canales POS, ecommerce, ventas, cobros, compras, nómina, inventario, comisiones, devoluciones y bancos a eventos, submayores, cuentas y dimensiones. Ningún canal que genere ingresos/egresos se activa sin mapping, prueba de idempotencia y conciliación de totales.

## Gate de activación

`BLOCKED` mientras haya: identidad fiscal incongruente; marco contable no aprobado; mapeos sin resolver; diferencia material de apertura; auxiliar sin detalle; banco no conciliado; inventario/activo no soportado; atributos fiscales sin evidencia; permisos en conflicto; fuente normativa crítica vencida; o pruebas críticas fallidas.

`READY_FOR_REVIEW` significa que los controles técnicos pasaron pero falta aprobación profesional. `APPROVED` significa que el responsable independiente aprobó el dossier. `ACTIVE` requiere activación controlada y primer periodo monitoreado.

## Fuentes regulatorias y límite del sistema

El perfil mexicano debe identificar las obligaciones concretas de cada contribuyente. El SAT indica que la inscripción de una persona moral nueva al RFC se tramita por su representante legal y se funda, entre otras disposiciones, en CFF art. 27. El CFF regula la contabilidad y su conservación (arts. 28 y 30); las obligaciones concretas dependen del régimen y actividad. NIF 2026 se debe consultar desde la edición oficial con licencia adecuada cuando aplique. Para empleadores, se habilita el perfil IMSS/INFONAVIT con sus procesos oficiales. Entes públicos usan un perfil separado LGCG/CONAC.

Fuentes de referencia consultadas: SAT “Inscribe tu empresa en el RFC” (https://wwwmat.sat.gob.mx/tramites/33804/inscribe-tu-empresa-en-el-rfc); CFF Cámara de Diputados (https://www.diputados.gob.mx/LeyesBiblio/pdf/CFF.pdf); CINIF NIF 2026 (https://cinif.org.mx/normatividad_NIF2026.php); LSS (https://www.imss.gob.mx/sites/all/statics/pdf/leyes/LSS.pdf); LGCG/CONAC (https://www.conac.gob.mx/es/CONAC/Normatividad_Vigente).

**Estado:** especificación, no implementación. Cada regla debe verificarse contra fuente oficial y vigencia al momento de activarse.