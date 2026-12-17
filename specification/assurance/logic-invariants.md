# Contratos lógicos e invariantes financieros

## Invariantes transversales

- Tenant isolation: ningún actor accede a organización/entidad fuera de su membership y permisos.
- Idempotencia: retries y eventos duplicados nunca duplican un efecto financiero.
- Atomicidad: una póliza se contabiliza completa o no se contabiliza.
- Linaje: registros materiales conservan source refs, actor, regla, config, timestamps y trace ID.
- Vigencia: regla, autorización y perfil deben ser válidos para la fecha efectiva.
- Inmutabilidad: asientos posteados no se editan ni eliminan; se corrigen por reversa/ajuste vinculado.
- Segregación: solicitar, preparar, aprobar y liberar pueden requerir personas distintas.
- No false success: un timeout externo no equivale a pago o presentación confirmados.
- Reconciliación: auxiliares y submayores deben cuadrar con sus cuentas de control o generar diferencias explícitas.
- Reproducibilidad: inputs, reglas y configuración versionados permiten reconstruir cálculos.

## ACC-POST-001 — posting

Precondiciones: entidad activa, actor autorizado, periodo abierto, operación identificada, evidencia aceptada, cuentas válidas, reglas vigentes, checkpoints aprobados y llave idempotente.

Invariantes: Debe=Haber exacto según política de moneda/escala; sin duplicados; sin cuentas inactivas; sin posting a periodo cerrado; referencias dentro de la entidad; sin posting parcial.

Postcondiciones: journal, líneas, audit record y outbox confirmados atómicamente; source refs y snapshots preservados.

Fallos: rollback completo; reintento devuelve resultado previo.

## TAX-CALC-001 — cálculo fiscal

Contribuyente, régimen, obligación, jurisdicción, periodo y reglas de autoridad primaria deben estar verificados. Cada base/tasa/retención/ajuste/rounding guarda referencia. Resultado reproducible. Prepared, approved, submitted, acknowledged y paid son estados distintos. La IA no es autoridad fiscal.

## PAYMENT-EXEC-001 — pago

Beneficiario verificado, obligación, importe, moneda, cuenta origen y aprobaciones validados. Cambios de cuenta requieren verificación independiente. Timeout = PENDING_CONFIRMATION; consultar banco antes de reintentar. Sólo confirmación verificable permite marcar PAID.

## RULE-ACTIVATE-001 — activación normativa

Fuente primaria, artículo/localizador, hash, publicación, vigencia, transitorios, alcance, pruebas, revisión profesional y aprobaciones antes de activar. No usar sólo IA o fuente secundaria. No recalcular silenciosamente periodos cerrados.

## PERIOD-CLOSE-001 — cierre

Bancos, AR/AP, nómina, inventarios, activos y feeds aplicables conciliados; diferencias materiales resueltas; ajustes aprobados; snapshot inmutable; periodo bloqueado.

## DAY-ZERO-OPEN-001 — apertura

Trial balance y auxiliares importados con source snapshots; mapping aprobado; suma Debe=Haber; AR/AP/bancos/inventario/activos/deuda/nómina/impuestos concilian cuando aplique; diferencias materiales bloquean activación.
