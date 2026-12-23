# NODALTRA Accounting OS — startup blueprint 2027–2028

**Tipo de documento:** estrategia de negocio y producto  
**Horizonte:** diciembre de 2026 a diciembre de 2028  
**Mercado inicial:** México  
**Estado:** propuesta estratégica; no equivale a producto terminado ni a certificación fiscal.

## 1. Tesis de empresa

NODALTRA Accounting OS será una plataforma B2B de operaciones contables y financieras que conecta a despachos contables con las empresas que atienden. Recibe información desde su origen, organiza documentos y obligaciones, prepara trabajo contable verificable, identifica excepciones y ayuda al profesional a decidir con evidencia.

**Categoría:** Accounting Operations System / Finance Operations SaaS.  
**Promesa comercial:** menos seguimiento manual, expedientes más completos y trabajo contable más controlable.  
**No prometer:** contabilidad autónoma infalible, cumplimiento fiscal garantizado, presentación automática de declaraciones o sustitución del criterio profesional.

La unidad de valor no es “una respuesta de IA”. Es un expediente completo, trazable y listo para revisión, conectado con el proceso que lo originó.

## 2. Problema que resuelve

El proceso típico está distribuido entre WhatsApp, correo, carpetas, hojas de cálculo, sistemas de facturación, bancos y criterio individual del contador. Esto genera:

- Solicitudes repetidas de documentos y datos.
- Archivos tardíos, duplicados, ilegibles o sin contexto.
- Falta de correspondencia entre CFDI, pagos, bancos y pólizas.
- Excepciones detectadas cerca de la fecha límite.
- Trabajo de cierre concentrado al final del periodo.
- Poca visibilidad para el dueño de la empresa sobre su situación financiera.
- Riesgo operativo cuando el conocimiento reside en una sola persona.

El primer producto debe reducir la fricción documental y de seguimiento. La contabilización, el cálculo fiscal y los actos con efectos legales se incorporan después de tener pruebas, controles y revisión profesional suficientes.

## 3. Mercado y segmento de entrada

### Evidencia de mercado

Los Censos Económicos 2024 de INEGI reportaron aproximadamente 5.46 millones de unidades económicas del sector privado y empresas paraestatales en el universo correspondiente. Para 2023, 28.8% de las unidades económicas reportaron uso de sistemas contables o contratación de servicios de contabilidad externa; 71.2% no reportó ninguna de esas dos modalidades. La adopción reportada fue mucho menor entre microestablecimientos que entre empresas medianas y grandes.

Esta cifra no debe interpretarse como cinco millones de compradores potenciales ni como una medición de disposición a pagar. Sirve para identificar una brecha de formalización y gestión que debe validarse por segmento.

Fuente:
- https://www.inegi.org.mx/contenidos/programas/ce/2024/doc/ro_infsc_ce24.pdf
- https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2025/ce/CE2024_def_RR.pdf

### Beachhead: despachos contables

**Perfil de cliente ideal inicial — hipótesis para entrevistas:**
- Despacho independiente o regional.
- 2–20 personas en el equipo.
- 50–400 empresas atendidas, por validar.
- Usa correo, mensajería, hojas de cálculo y uno o varios sistemas contables.
- Pierde tiempo persiguiendo documentos, aclarando diferencias y preparando cierres.
- Tiene un socio o gerente que puede decidir una compra pequeña sin comité corporativo.

**Comprador:** socio, director o gerente del despacho.  
**Usuario diario:** auxiliares, contadores y revisores.  
**Usuario externo:** dueño, administrador o responsable financiero de la empresa cliente.

El despacho es el canal de distribución inicial: una relación comercial puede abrir múltiples cuentas empresariales, manteniendo cada empresa separada por tenant, entidad legal y permisos.

### Segundo segmento: empresas

Priorizar empresas que ya reconocen el valor de tener sus documentos, cuentas por pagar/cobrar y obligaciones ordenadas, aunque no tengan un departamento financiero sofisticado. No intentar vender a todos los micro negocios simultáneamente.

### Segmentación inicial por problema

1. Despachos con alta carga de recolección y seguimiento documental.
2. Empresas con muchos CFDI, pagos parciales y conciliaciones.
3. Empresas con múltiples sucursales o entidades legales.
4. Negocios con compras, ventas, inventarios y gastos recurrentes.
5. Despachos que quieren ofrecer control financiero y reportes periódicos, además del cumplimiento fiscal.

## 4. Posicionamiento competitivo

No competir inicialmente como otro ERP generalista ni como otro facturador. Posicionarse como la capa operativa que conecta personas, documentos, reglas, evidencia y sistemas existentes.

| Categoría competitiva | Qué resuelve | Espacio de diferenciación |
|---|---|---|
| ERP / contabilidad tradicional | Registro, pólizas, reportes | Orquestar el trabajo previo y posterior al registro |
| Facturación / PAC | Emisión y timbrado | Vincular factura, evidencia, pago y tratamiento contable |
| Gestión de despachos | Clientes, tareas y expedientes | Automatización basada en documentos y reglas verificables |
| OCR / captura | Extraer campos | Validación semántica, contexto y flujo de aprobación |
| Copilotos de IA | Consultar y redactar | Ejecutar tareas acotadas con permisos, pruebas y auditoría |
| BPO contable | Operar procesos por personas | Estandarizar, medir y escalar el servicio profesional |

La plataforma debe integrarse con sistemas existentes cuando sea más seguro y barato hacerlo. No forzar migraciones de contabilidad como condición de entrada.

## 5. Producto inicial vendible

### Oferta de entrada: Document Operations Desk

Un flujo acotado para un despacho y un grupo autorizado de empresas:

1. El despacho crea una entidad y asigna responsables.
2. La empresa carga documentos por portal o canal aprobado.
3. El sistema registra origen, fecha, versión, hash y estado.
4. El motor valida formato, duplicados y campos obligatorios.
5. La IA extrae y clasifica como propuesta, mostrando evidencia y confianza.
6. El sistema identifica faltantes y abre una tarea para la persona correcta.
7. El contador revisa, acepta, rechaza o solicita aclaración.
8. El expediente conserva historial, comentarios y decisiones.
9. El despacho recibe una vista de pendientes, completitud y fechas.
10. El cliente recibe un reporte de lo recibido, lo que falta y el siguiente paso.

**Límite inicial:** el producto no presenta declaraciones, no timbra CFDI, no ejecuta transferencias y no contabiliza automáticamente operaciones reales hasta superar las puertas correspondientes.

### Resultado que se vende

- Menos mensajes de seguimiento por expediente.
- Menor tiempo entre solicitud y recepción.
- Menos documentos duplicados o sin clasificar.
- Mayor porcentaje de expedientes completos antes del corte.
- Menor tiempo humano de preparación y revisión.

Los resultados son hipótesis de producto y deben medirse contra una línea base del cliente.

## 6. Modelo de negocio

### Modelo recomendado

SaaS B2B por despacho, con capacidad incluida y crecimiento por entidades legales activas, volumen documental o módulos. Evitar cobrar por asiento de usuario al principio: los despachos necesitan incluir al cliente final sin crear fricción.

Ingresos complementarios:
- Implementación y configuración.
- Migración estructurada de expedientes autorizados.
- Módulos premium de conciliación, cierre y analítica.
- Integraciones de terceros cobradas transparentemente.
- Plan empresarial con SSO, políticas avanzadas y soporte contractual.

### Hipótesis de precio para experimentos, no tarifa validada

| Oferta | Banda de prueba | Unidad |
|---|---:|---|
| Diagnóstico de proceso | MXN $1,500–$3,500 | Proyecto fijo |
| Piloto asistido de expediente | MXN $3,500–$8,000 | Proyecto acotado |
| Despacho inicial | MXN $1,990–$4,990 | Mensual por despacho |
| Despacho de mayor volumen | MXN $5,000–$12,000 | Mensual, según entidades y volumen |
| Configuración / migración | Cotización fija | Una sola vez |

Validar disposición a pagar con contratos reales. No publicar estos rangos como precios oficiales antes de comprobar costo de servicio, uso, conversión y retención.

### Lógica de unidad económica

- MRR = despachos activos × ingreso mensual medio por despacho + módulos adicionales.
- Margen bruto = ingresos menos infraestructura variable, OCR/IA, almacenamiento, soporte y operación directamente atribuible.
- CAC = gasto comercial atribuible / nuevos despachos pagadores.
- Recuperación CAC = CAC / margen bruto mensual por cuenta.
- Retención neta = expansión y contracción de ingresos de la cohorte, considerando cancelaciones.

No escalar adquisición hasta que el costo por expediente y el tiempo de soporte sean conocidos.

## 7. Distribución y ventas

### Canal inicial

Venta remota, directa y consultiva a despachos. El mensaje debe hablar de un problema operativo observable, no de IA genérica.

**Guion de diagnóstico:**
1. ¿Cómo reciben hoy los documentos de cada empresa?
2. ¿Cuántas veces deben pedir un mismo documento?
3. ¿Cómo saben qué falta antes del cierre?
4. ¿Dónde se registran las diferencias entre CFDI, bancos y pólizas?
5. ¿Cuántas horas dedica el equipo a seguimiento y clasificación?
6. ¿Qué error o retraso genera mayor costo?
7. ¿Qué proceso aceptarían probar sin cambiar su sistema contable?

### Embudo de validación inicial

Objetivos de actividad para la primera cohorte, no pronósticos:
- 20 despachos contactados individualmente.
- 5 entrevistas de proceso.
- 3 diagnósticos documentados.
- 1 piloto pagado y de alcance fijo.
- 1 caso con línea base, resultados y autorización de referencia comercial.

No enviar documentos sensibles por correo de prospección ni solicitar contraseñas, e.firma, CSD o expedientes reales durante una demostración.

### Venta de servicio antes que SaaS completo

Mientras las puertas de producción sigan abiertas, se puede vender un diagnóstico manual de proceso y diseño de flujo con datos ficticios o anonimizados. No vender acceso a un sistema no desplegado ni afirmar que una automatización ya existe.

## 8. Arquitectura empresarial y de producto

- **Identidad y acceso:** OIDC, miembros, roles, permisos y separación de funciones.
- **Organizaciones:** despacho, empresa cliente, entidades legales y sucursales.
- **Aplicación:** portal del despacho, portal de empresa y consola interna de revisión.
- **API:** Cloudflare Worker existente, con contratos versionados.
- **Datos:** PostgreSQL dedicado para Accounting OS, RLS y migraciones verificables.
- **Documentos (fase sin presupuesto):** referencias HTTPS privadas a archivos conservados por el cliente en su proveedor. No se copian ni descargan bytes. El proveedor del cliente controla permisos, retención, escaneo y eliminación. R2 u otro storage será un adaptador futuro opcional, sujeto a ingresos y presupuesto aprobado.
- **Procesamiento:** colas/outbox para tareas idempotentes y reintentos observables.
- **Reglas:** versiones efectivas por fecha, jurisdicción, entidad y tipo de operación.
- **IA:** extracción y agentes especializados detrás de políticas de autorización.
- **Evidencia:** auditoría append-only, fuente, versión, aprobación, reversión y resultado.
- **Integraciones:** adaptadores desacoplados para SAT/CFDI, PAC, bancos, nómina y sistemas contables.

No compartir tablas, documentos, buckets o credenciales con otros productos NODALTRA por conveniencia. Una integración comercial entre productos debe usar contratos explícitos, scopes y límites de datos.

## 9. Estrategia de confianza

El cliente debe poder responder:
- ¿Quién puede ver cada documento?
- ¿Qué proceso de IA lo leyó?
- ¿Qué regla y versión se aplicó?
- ¿Qué cambió y quién lo aprobó?
- ¿Se puede reconstruir o revertir una operación?
- ¿Cómo se recuperan los datos ante un incidente?
- ¿Cuánto tiempo se retienen y cómo se eliminan?

Cada agente tendrá identidad propia, permisos mínimos, entradas delimitadas, acciones permitidas, presupuesto, timeout, pruebas y registro de ejecución. No se permitirá que un agente tenga acceso general a credenciales o escriba directamente al ledger sin un servicio de dominio y sus controles.

## 10. Métricas de producto y negocio

**Adopción:** despachos activos, empresas activadas por despacho, documentos por empresa y usuarios activos.  
**Operación:** tiempo solicitud–recepción, completitud antes del corte, documentos duplicados, pendientes vencidos, minutos humanos por expediente.  
**Calidad:** precisión por campo, porcentaje de extracción corregida, tasa de falsos positivos, conciliaciones confirmadas, reversas y errores escapados.  
**Finanzas SaaS:** MRR, ARPA, margen bruto, CAC, recuperación de CAC, churn y expansión.  
**Seguridad:** incidentes, accesos denegados, excepciones de RLS, tiempo de respuesta y éxito de restauraciones.

Nunca optimizar el porcentaje de automatización si aumenta errores financieros o riesgo de cumplimiento.

## 11. Secuencia de crecimiento

### 2027 — ganar el flujo operativo

- Importar y reconciliar especificaciones originales.
- Cerrar las puertas de infraestructura y seguridad.
- Construir el portal mínimo de despacho y empresa.
- Validar el flujo documental y las tareas de revisión.
- Probar con despachos pequeños y empresas autorizadas.
- Incorporar contabilización sugerida, conciliación y cierres solamente con pruebas contables y aprobación profesional.
- Medir retención, costo de soporte y margen antes de ampliar el mercado.

### 2028 — convertirse en infraestructura conectada

- Ampliar agentes especializados y su gobierno.
- Conectar bancos, PAC, nómina y plataformas contables mediante integraciones autorizadas.
- Añadir cierre continuo, análisis de flujo de caja y explicaciones de variaciones.
- Introducir API para aliados y despachos multi-sucursal.
- Expandir por sector y complejidad fiscal con reglas versionadas.
- Evaluar mercados adicionales solo después de validar el modelo mexicano.

## 12. Riesgos y decisiones

| Riesgo | Respuesta |
|---|---|
| IA incorrecta | Propuestas, umbrales de confianza, revisión, golden tests y bloqueo de acciones críticas |
| Normativa cambiante | Fuentes oficiales, reglas versionadas, doble revisión y pruebas de regresión |
| Fuga entre empresas | RLS, pruebas negativas, permisos mínimos y bases separadas por producto |
| Dependencia de terceros | Adaptadores, exportación y fallback manual |
| Alto costo de OCR/IA | Enrutamiento por tarea, límites, caché y medición por expediente |
| Venta antes de madurez | Oferta de diagnóstico explícita y gates contractuales |
| Producto demasiado amplio | Empezar por intake, faltantes, revisión y evidencia |

## 13. Criterio de éxito de la startup

La startup habrá validado su primer wedge cuando un despacho pague, use el flujo de forma recurrente, incorpore empresas sin soporte intensivo y demuestre una reducción verificable del trabajo manual sin elevar las tasas de error.

La meta no es demostrar que la IA puede reemplazar al contador. Es permitir que el contador atienda más empresas con más control, mejor información y menos trabajo repetitivo.
