# Day-Zero Readiness Checklist

Cada gate se evalúa según el tipo de entidad y sus actividades. `NOT_APPLICABLE` exige razón, evidencia de alcance y aprobador; no es una forma de ignorar un requisito.

| Gate | Requisito | Greenfield | Migración | Evidencia mínima | Bloquea activación |
|---|---|---:|---:|---|---:|
| DZ-01 | Identidad/forma jurídica/representación | Sí | Sí | Documento legal y facultades | Sí |
| DZ-02 | RFC, régimen, actividades y obligaciones | Sí | Sí | CSF/consulta autorizada y revisión | Sí |
| DZ-03 | Jurisdicción federal/estatal/local | Sí | Sí | Matriz de obligaciones | Sí |
| DZ-04 | Perfil de negocio e industria | Sí | Sí | Mapa de procesos y módulos | Sí |
| DZ-05 | Marco y libros contables aprobados | Sí | Sí | Decisión profesional versionada | Sí |
| DZ-06 | Catálogo y mapeo completos | Sí | Sí | Catálogo y mapping report | Sí |
| DZ-07 | Políticas y dimensiones | Sí | Sí | Política, centros y sucursales | Sí |
| DZ-08 | Periodos y fecha de corte | Sí | Sí | Calendario y source snapshot | Sí |
| DZ-09 | Capital/equity y financiamiento inicial | Cuando aplique | Sí | Actas/contratos y evidencia bancaria | Sí |
| DZ-10 | Balanza inicial | Cero/primeros eventos | Sí | TB y lote de apertura | Sí |
| DZ-11 | AR/AP a nivel partida | Cuando aplique | Sí | Facturas y auxiliares | Sí |
| DZ-12 | Bancos/caja conciliados | Sí | Sí | Estados y arqueos | Sí |
| DZ-13 | Inventario valuado | Si existe | Si existe | Conteo, costos y método | Sí cuando aplique |
| DZ-14 | Activos fijos y depreciación | Si existe | Si existe | Registro y schedules | Sí cuando aplique |
| DZ-15 | Deuda/arrendamientos/contratos | Si existe | Si existe | Contratos y estados | Sí cuando aplique |
| DZ-16 | Nómina y obligaciones laborales | Si emplea | Si emplea | Expediente y saldos | Sí cuando aplique |
| DZ-17 | Posiciones fiscales y atributos | Si existen | Sí | Declaraciones y acuses | Sí cuando aplique |
| DZ-18 | Prepagados, devengos y provisiones | Si existen | Sí | Contratos y cálculos | Sí cuando aplique |
| DZ-19 | Archivo histórico y hashes | No necesariamente | Sí | Source snapshot y hashes | Sí para migración |
| DZ-20 | Conciliación auxiliares vs GL | Primer ciclo | Sí | Tie-out report | Sí |
| DZ-21 | Segregación de funciones | Sí | Sí | Roles y SoD test | Sí |
| DZ-22 | Fuentes normativas y parámetros frescos | Sí | Sí | Coverage/freshness report | Sí para cálculos afectados |
| DZ-23 | Dry run/parallel run | Sí en alcance definido | Sí | Test results and diffs | Sí |
| DZ-24 | Aprobación independiente | Sí | Sí | Decision dossier | Sí |
| DZ-25 | Activación y primer periodo reforzado | Sí | Sí | Activation log and assurance plan | Sí |

## Resultado

- `BLOCKED`: falta un requisito, existe diferencia material o falla un control.
- `READY_FOR_REVIEW`: todos los gates técnicos aplicables pasan.
- `APPROVED`: revisión profesional y autorización independiente registradas.
- `ACTIVE`: apertura/zero baseline y workflows están activados.

No se promete "contabilidad completa desde el primer minuto" cuando faltan documentos o actos externos. La plataforma debe mostrar la limitación y pedir evidencia en vez de inventar datos.

| DZ-26 | Matriz de obligaciones aplicables por entidad, actividad y jurisdicción | Sí | Sí | Matriz versionada con fuente/alcance y razones de N/A | Sí |
| DZ-27 | Inscripciones, certificados, permisos y registros externos | Según actividad | Sí | Referencia, autoridad, vigencia y evidencia; metadata de vault | Sí cuando aplique |
| DZ-28 | Todos los canales y flujos de ingresos/egresos mapeados | Sí | Sí | Mapa source-to-event-to-subledger-to-account | Sí |
| DZ-29 | Emisión CFDI, cobros, series/certificados y conciliación de ventas probados | Si emite CFDI | Sí | Prueba autorizada y conciliación de prueba | Sí cuando aplique |
| DZ-30 | Integraciones operativas verificadas con idempotencia y totales de control | Si hay fuentes integradas | Sí | Heartbeat, secuencias, totales y replay test | Sí cuando sea fuente crítica |