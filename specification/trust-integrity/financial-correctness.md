# Financial Correctness & Assurance

## Data lineage

Separar raw evidence, extracted data, verified facts, economic event, operational transaction, accounting/tax decision, posted record, reconciliation. Cada dato derivado debe señalar método y source location. No sobrescribir fuente original; una corrección crea nueva versión.

## Invariantes

- Debe=Haber exacto según moneda/escala/política.
- Journal, líneas, audit y outbox atómicos.
- Idempotency key y duplicate events no producen doble efecto.
- Periodo abierto y entidad/cuenta permitidos.
- Journal posteado inmutable; correction vía reversa/ajuste.
- Regla/config snapshot y evidencia ligados a la operación.
- Subledgers concilian con cuentas de control.
- Timeout externo = PENDING_CONFIRMATION, no PAID/SUBMITTED.
- Regla no aplicable/vencida bloquea el cálculo dependiente.
- IA no es fuente normativa ni autoridad para aprobar.

## Motor determinista

Cálculos contables/fiscales finales en lógica determinista versionada. Guardar input snapshot, ruleset, config, build, moneda, precisión, redondeo y trace ID. Usar DECIMAL/NUMERIC, nunca float binario como verdad monetaria.

## Reconciliación independiente

Venta ↔ CFDI ↔ AR ↔ cobro ↔ banco; compra ↔ recepción ↔ CFDI ↔ AP ↔ pago; nómina ↔ incidencias ↔ CFDI ↔ dispersión ↔ banco; inventario/activos ↔ movimiento ↔ valuación ↔ mayor; tax workpaper ↔ CFDI/ledger ↔ declaración ↔ acuse/pago.

La segunda verificación no debe reutilizar ciegamente el mismo cálculo o los mismos datos erróneos del primer proceso.
