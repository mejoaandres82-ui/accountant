# Migration & Cutover Control Specification

## Objetivo
Mover una entidad existente desde software anterior, Excel, despacho previo o sistema manual a NODALTRA con fecha de corte, fuente congelada, mapping aprobado y conciliación de cada saldo relevante.

## Reglas de corte
- El cutover date debe definirse con zona horaria, fin de día y periodo contable.
- El sistema origen se exporta en modo snapshot; el hash y timestamp se conservan.
- Se decide explícitamente si se migran transacciones históricas, saldos de apertura y partidas abiertas; no confundirlos.
- Los periodos cerrados no se vuelven a contabilizar; la evidencia histórica puede conservarse sin efecto contable nuevo.
- Las operaciones posteriores al corte tienen una sola fuente de captura para evitar doble libro.

## Tres estrategias permitidas
1. **Full history migration:** útil cuando se necesita reconstruir comparativos y trazabilidad en NODALTRA. Requiere importar el detalle con IDs fuente, fechas, documentos y status de posting.
2. **Opening-balance + open-items migration:** importar saldos iniciales y auxiliares abiertos; archivar histórico fuera del ledger activo con índice y evidencia. Es menor alcance, pero requiere tie-out fuerte.
3. **Current-period takeover:** migrar el saldo al inicio del periodo y todas las operaciones del periodo actual; conciliar con las declaraciones y cierres ya realizados.

La elección depende de requerimientos de reporting, auditoría, obligaciones de conservación y contrato con el cliente.

## Reconciliación requerida
- Trial balance: origen = destino por cuenta, moneda, entidad y periodo.
- AR: total de facturas abiertas por cliente = cuenta de control.
- AP: total de facturas abiertas por proveedor = cuenta de control.
- Bancos: saldo contable + partidas conciliatorias = saldo según estado al corte.
- Inventario: cantidad por item/ubicación/lote y valorización = cuenta de inventario.
- Activos: costo, depreciación acumulada, deterioro y NBV = auxiliar y GL.
- Deuda: principal, intereses devengados y pagos pendientes = estado/contrato.
- Payroll: pasivos por empleado = cuentas de control y documentación laboral.
- Tax: saldos a favor, impuestos pendientes y atributos fiscales = declaraciones/acuse/pago.
- Equity: capital, aportaciones y utilidades retenidas = documentos corporativos/financieros.

## Criterio de aceptación
No hay activación si existe una diferencia sin dueño, explicación, evidencia y aprobación conforme a política. Se prohíben asientos de cuadratura automática a capital, resultados acumulados o cuentas de suspense.