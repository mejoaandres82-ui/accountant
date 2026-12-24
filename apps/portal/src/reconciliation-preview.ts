import { config } from "./config";

type ProposalRecord = {
  id: string;
  legal_entity_id: string;
  period_code: string;
  state: string;
  revision: number;
  blocking_issues: string[] | null;
  reconciliation_counts: Record<string, number> | null;
  classification_count: number;
};
type ProposalListResponse = {
  proposals?: ProposalRecord[];
  permissions?: { canPropose?: boolean; canReview?: boolean; canApprove?: boolean };
  error?: { message?: string };
};

export function openReconciliationPreview(token: string, organizationId: string, entityId: string): void {
  if (!entityId) { window.alert("Selecciona una entidad legal para conciliar."); return; }
  const base = config.apiBaseUrl + "/api/v1/orgs/" + encodeURIComponent(organizationId);
  const dialog = document.createElement("dialog");
  dialog.style.cssText = "width:min(760px,94vw);max-height:88vh;overflow:auto;border:1px solid #94a3b8;border-radius:12px;padding:24px;color:#172033";
  const title = document.createElement("h2");
  title.textContent = "Conciliación bancaria · propuestas";
  const note = document.createElement("p");
  note.textContent = "Las propuestas se guardan en el expediente contable y quedan sujetas a revisión. La aprobación no contabiliza ni crea asientos. Usa importes en centavos, como cadenas con signo.";
  const periodLabel = document.createElement("label");
  periodLabel.textContent = "Periodo contable (AAAA-MM)";
  periodLabel.style.cssText = "display:block;margin:12px 0 6px;font-weight:600";
  const period = document.createElement("input");
  period.type = "month";
  const now = new Date();
  period.value = String(now.getFullYear()) + "-" + String(now.getMonth() + 1).padStart(2, "0");
  period.style.cssText = "display:block;width:100%;box-sizing:border-box;padding:9px;margin-bottom:12px";
  const inputLabel = document.createElement("label");
  inputLabel.textContent = "Movimientos, reglas y registros a evaluar (JSON)";
  inputLabel.style.cssText = "display:block;margin:12px 0 6px;font-weight:600";
  const input = document.createElement("textarea");
  input.setAttribute("aria-label", "Movimientos, reglas y registros en JSON");
  input.style.cssText = "width:100%;height:230px;font:13px monospace;box-sizing:border-box";
  input.value = JSON.stringify({
    entries: [{ id: "e1", description: "Compra combustible", counterparty: "Estación Demo" }],
    rules: [{ id: "r1", version: 1, priority: 10, enabled: true,
      match: { field: "description", contains: "combustible" }, accountCode: "601" }],
    bank: [{ id: "b1", reference: "DEMO-1", currency: "MXN", amountMinor: "12500" }],
    ledger: [{ id: "l1", reference: "DEMO-1", currency: "MXN", amountMinor: "12500" }]
  }, null, 2);
  const create = document.createElement("button");
  create.className = "button button--primary";
  create.textContent = "Guardar propuesta en expediente";
  const reviewNoteLabel = document.createElement("label");
  reviewNoteLabel.textContent = "Motivo para rechazo o solicitud de corrección";
  reviewNoteLabel.style.cssText = "display:block;margin:16px 0 6px;font-weight:600";
  const reviewNote = document.createElement("textarea");
  reviewNote.rows = 2;
  reviewNote.placeholder = "Explica qué debe corregirse (mínimo 5 caracteres).";
  reviewNote.style.cssText = "width:100%;box-sizing:border-box;padding:8px";
  const close = document.createElement("button");
  close.className = "button button--secondary";
  close.textContent = "Cerrar";
  const output = document.createElement("pre");
  output.style.cssText = "white-space:pre-wrap;max-height:180px;overflow:auto";
  output.setAttribute("aria-live", "polite");
  const historyTitle = document.createElement("h3");
  historyTitle.textContent = "Expediente · propuestas recientes";
  const refresh = document.createElement("button");
  refresh.className = "button button--secondary";
  refresh.textContent = "Actualizar historial";
  const history = document.createElement("div");
  history.setAttribute("aria-live", "polite");
  history.style.cssText = "display:grid;gap:10px;margin:12px 0";
  close.onclick = () => dialog.close();
  dialog.addEventListener("close", () => dialog.remove());

  async function api(path: string, method = "GET", body?: unknown, idempotencyKey?: string): Promise<any> {
    const headers: Record<string, string> = { Authorization: "Bearer " + token, "Content-Type": "application/json" };
    if (idempotencyKey) headers["Idempotency-Key"] = idempotencyKey;
    const response = await fetch(base + path, {
      method, headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      credentials: "omit", cache: "no-store"
    });
    const result = await response.json() as { error?: { message?: string } };
    if (!response.ok) throw new Error(result.error?.message ?? "La operación no pudo completarse.");
    return result;
  }

  function proposalInput(): Record<string, unknown> {
    const parsed: unknown = JSON.parse(input.value);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("El JSON debe ser un objeto.");
    return { ...(parsed as Record<string, unknown>), legalEntityId: entityId, periodCode: period.value };
  }

  function actionButton(label: string, action: () => Promise<void>): HTMLButtonElement {
    const button = document.createElement("button");
    button.className = "button button--secondary";
    button.textContent = label;
    button.onclick = async () => {
      button.disabled = true;
      try { await action(); }
      catch (error) { output.textContent = error instanceof Error ? error.message : "No fue posible completar la acción."; }
      finally { button.disabled = false; }
    };
    return button;
  }

  async function refreshHistory(): Promise<void> {
    refresh.disabled = true;
    history.textContent = "Cargando propuestas…";
    try {
      const result = await api("/accounting-proposals?legalEntityId=" + encodeURIComponent(entityId)) as ProposalListResponse;
      const records = result.proposals ?? [];
      history.replaceChildren();
      create.hidden = result.permissions?.canPropose !== true;
      inputLabel.hidden = create.hidden;
      input.hidden = create.hidden;
      periodLabel.hidden = create.hidden;
      period.hidden = create.hidden;
      if (!records.length) {
        const empty = document.createElement("p");
        empty.textContent = "Todavía no hay propuestas guardadas para esta entidad.";
        history.append(empty);
      }
      for (const proposal of records) {
        const card = document.createElement("section");
        card.style.cssText = "border:1px solid #cbd5e1;border-radius:10px;padding:12px";
        const heading = document.createElement("strong");
        heading.textContent = proposal.period_code + " · " + proposal.state + " · revisión " + proposal.revision;
        const summary = document.createElement("p");
        const blockers = Array.isArray(proposal.blocking_issues) ? proposal.blocking_issues : [];
        summary.textContent = "Clasificaciones: " + proposal.classification_count +
          " · Conciliación: " + JSON.stringify(proposal.reconciliation_counts ?? {}) +
          (blockers.length ? " · Bloqueos: " + blockers.join(", ") : " · Sin bloqueos registrados");
        const controls = document.createElement("div");
        controls.style.cssText = "display:flex;gap:8px;flex-wrap:wrap;margin-top:8px";
        if (result.permissions?.canApprove === true && proposal.state === "pending" && blockers.length === 0) {
          controls.append(actionButton("Aprobar revisión", async () => {
            await api("/accounting-proposals/" + encodeURIComponent(proposal.id) + "/review", "PATCH",
              { expectedRevision: proposal.revision, decision: "approve" });
            output.textContent = "Aprobación guardada. No se generó ningún asiento contable.";
            await refreshHistory();
          }));
        }
        if (result.permissions?.canReview === true && proposal.state === "pending") {
          controls.append(actionButton("Solicitar corrección", async () => {
            await api("/accounting-proposals/" + encodeURIComponent(proposal.id) + "/review", "PATCH",
              { expectedRevision: proposal.revision, decision: "request_correction", note: reviewNote.value });
            output.textContent = "Solicitud de corrección guardada.";
            await refreshHistory();
          }));
          controls.append(actionButton("Rechazar", async () => {
            await api("/accounting-proposals/" + encodeURIComponent(proposal.id) + "/review", "PATCH",
              { expectedRevision: proposal.revision, decision: "reject", note: reviewNote.value });
            output.textContent = "Rechazo guardado.";
            await refreshHistory();
          }));
        }
        if (result.permissions?.canPropose === true && proposal.state === "correction_requested") {
          controls.append(actionButton("Reenviar versión corregida", async () => {
            const revised = proposalInput();
            revised.expectedRevision = proposal.revision;
            await api("/accounting-proposals/" + encodeURIComponent(proposal.id) + "/resubmit", "POST", revised);
            output.textContent = "Nueva versión guardada; el historial de revisión anterior se conserva.";
            await refreshHistory();
          }));
        }
        card.append(heading, summary);
        if (controls.childElementCount) card.append(controls);
        history.append(card);
      }
      if (result.permissions?.canReview !== true && result.permissions?.canPropose !== true) {
        history.textContent = "Tu rol no tiene permisos para consultar propuestas.";
      }
    } catch (error) {
      history.textContent = error instanceof Error ? error.message : "No fue posible cargar el historial.";
    } finally {
      refresh.disabled = false;
    }
  }

  create.onclick = async () => {
    create.disabled = true;
    output.textContent = "Guardando propuesta…";
    try {
      const result = await api("/accounting-proposals", "POST", proposalInput(), crypto.randomUUID());
      output.textContent = JSON.stringify(result, null, 2);
      await refreshHistory();
    } catch (error) {
      output.textContent = error instanceof Error ? error.message : "No fue posible guardar la propuesta.";
    } finally {
      create.disabled = false;
    }
  };
  refresh.onclick = () => { void refreshHistory(); };

  dialog.append(title, note, periodLabel, period, inputLabel, input, create,
    reviewNoteLabel, reviewNote, output, historyTitle, refresh, history, close);
  document.body.append(dialog);
  dialog.showModal();
  void refreshHistory();
}
