import { config } from "./config";

export function openReconciliationPreview(token: string, organizationId: string, entityId: string): void {
  if (!entityId) { window.alert("Selecciona una entidad legal para conciliar."); return; }
  const dialog = document.createElement("dialog");
  dialog.style.cssText = "width:min(620px,90vw);border:1px solid #94a3b8;border-radius:12px;padding:24px;color:#172033";
  const title = document.createElement("h2");
  title.textContent = "Conciliación bancaria · vista previa";
  const note = document.createElement("p");
  note.textContent = "Solo evaluación: no guarda ni contabiliza. Usa datos sintéticos; cada fila requiere id, reference, currency y amountMinor (centavos con signo).";
  const input = document.createElement("textarea");
  input.setAttribute("aria-label", "Movimientos de banco y libro en JSON");
  input.style.cssText = "width:100%;height:210px;font:13px monospace;box-sizing:border-box";
  input.value = JSON.stringify({
    bank: [{ id: "b1", reference: "DEMO-1", currency: "MXN", amountMinor: "12500" }],
    ledger: [{ id: "l1", reference: "DEMO-1", currency: "MXN", amountMinor: "12500" }]
  }, null, 2);
  const run = document.createElement("button");
  run.className = "button button--primary"; run.textContent = "Evaluar conciliación";
  const close = document.createElement("button");
  close.className = "button button--secondary"; close.textContent = "Cerrar";
  const output = document.createElement("pre");
  output.style.cssText = "white-space:pre-wrap;max-height:220px;overflow:auto";
  output.setAttribute("aria-live", "polite");
  close.onclick = () => dialog.close();
  dialog.addEventListener("close", () => dialog.remove());
  run.onclick = async () => {
    run.disabled = true; output.textContent = "Evaluando…";
    try {
      const data: unknown = JSON.parse(input.value);
      if (!data || typeof data !== "object" || Array.isArray(data)) throw new Error("JSON inválido.");
      const payload = data as Record<string, unknown>;
      const response = await fetch(`${config.apiBaseUrl}/api/v1/orgs/${encodeURIComponent(organizationId)}/bank-reconciliation/preview`, {
        method: "POST", headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ legalEntityId: entityId, bank: payload.bank, ledger: payload.ledger }),
        credentials: "omit", cache: "no-store"
      });
      const result = await response.json() as { error?: { message?: string }; counts?: unknown; groups?: unknown; requiresReview?: boolean };
      if (!response.ok) throw new Error(result.error?.message ?? "No fue posible evaluar.");
      output.textContent = JSON.stringify({ counts: result.counts, groups: result.groups, requiresReview: result.requiresReview }, null, 2);
    } catch (error) { output.textContent = error instanceof Error ? error.message : "Error de evaluación."; }
    finally { run.disabled = false; }
  };
  dialog.append(title, note, input, run, close, output);
  document.body.append(dialog);
  dialog.showModal();
}
