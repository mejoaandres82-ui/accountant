import { config } from "./config";

type BankAccount = {
  id: string;
  bank_name: string;
  account_reference_masked: string;
  currency_code: string;
  verification_status: string;
  mapping_id: string | null;
  ledger_account_id: string | null;
  reference_mode: string | null;
  account_code: string | null;
  account_name: string | null;
};
type LedgerAccount = {
  id: string;
  account_code: string;
  account_name: string;
  account_type: string;
  normal_balance: string;
};
type Movement = {
  id: string;
  external_reference: string | null;
  booking_date: string;
  amount: string;
  currency_code: string;
  description: string;
  match_status: string;
  reconciliation_match_id: string | null;
  reconciliation_status: string | null;
  matched_amount: string | null;
};
type AccountsResponse = {
  bankAccounts?: BankAccount[];
  ledgerAccounts?: LedgerAccount[];
  canConfigureMapping?: boolean;
  error?: { message?: string };
};
type BatchResponse = {
  batch?: {
    id: string;
    source_file_name: string;
    statement_period_start: string;
    statement_period_end: string;
    opening_balance: string;
    closing_balance: string;
    currency_code: string;
    row_count: number;
  };
  movements?: Movement[];
  error?: { message?: string };
};

export function openReconciliationPreview(token: string, organizationId: string, entityId: string): void {
  if (!entityId) { window.alert("Selecciona una entidad legal para importar un estado de cuenta."); return; }
  const base = config.apiBaseUrl + "/api/v1/orgs/" + encodeURIComponent(organizationId);
  const dialog = document.createElement("dialog");
  dialog.style.cssText = "width:min(900px,95vw);max-height:90vh;overflow:auto;border:1px solid #cbd5e1;border-radius:14px;padding:24px;color:#172033";
  const title = document.createElement("h2");
  title.textContent = "Conciliación bancaria · importación CSV";
  const note = document.createElement("p");
  note.textContent = "El archivo se procesa en memoria y no se conserva. Los movimientos se guardan en PostgreSQL; solo se proponen coincidencias exactas contra asientos ya contabilizados. La aprobación no modifica el libro mayor.";
  const bankLabel = document.createElement("label");
  bankLabel.textContent = "Cuenta bancaria verificada";
  bankLabel.style.cssText = "display:block;font-weight:600;margin:14px 0 6px";
  const bankSelect = document.createElement("select");
  bankSelect.style.cssText = "width:100%;box-sizing:border-box;padding:10px";
  const mappingStatus = document.createElement("p");
  mappingStatus.style.cssText = "font-size:13px;color:#475569;margin:6px 0 12px";
  const mappingPanel = document.createElement("section");
  mappingPanel.style.cssText = "padding:14px;border:1px solid #e2e8f0;border-radius:10px;margin:12px 0";
  const mappingTitle = document.createElement("strong");
  mappingTitle.textContent = "Vincular la cuenta bancaria con el mayor";
  const ledgerLabel = document.createElement("label");
  ledgerLabel.textContent = "Cuenta contable de efectivo/bancos";
  ledgerLabel.style.cssText = "display:block;font-weight:600;margin:12px 0 6px";
  const ledgerSelect = document.createElement("select");
  ledgerSelect.style.cssText = "width:100%;box-sizing:border-box;padding:10px";
  const referenceLabel = document.createElement("label");
  referenceLabel.textContent = "Referencia para comparar";
  referenceLabel.style.cssText = "display:block;font-weight:600;margin:12px 0 6px";
  const referenceMode = document.createElement("select");
  referenceMode.style.cssText = "width:100%;box-sizing:border-box;padding:10px";
  const optionTransaction = document.createElement("option");
  optionTransaction.value = "transaction_number";
  optionTransaction.textContent = "Número de operación (transaction_number)";
  const optionEntry = document.createElement("option");
  optionEntry.value = "entry_number";
  optionEntry.textContent = "Número de póliza (entry_number)";
  referenceMode.append(optionTransaction, optionEntry);
  const saveMapping = document.createElement("button");
  saveMapping.className = "button button--secondary";
  saveMapping.textContent = "Guardar vinculación";
  saveMapping.style.marginTop = "12px";
  const periodLabel = document.createElement("label");
  periodLabel.textContent = "Periodo contable";
  periodLabel.style.cssText = "display:block;font-weight:600;margin:14px 0 6px";
  const period = document.createElement("input");
  period.type = "month";
  const today = new Date();
  period.value = String(today.getFullYear()) + "-" + String(today.getMonth() + 1).padStart(2, "0");
  period.style.cssText = "display:block;width:100%;box-sizing:border-box;padding:10px";
  const openingLabel = document.createElement("label");
  openingLabel.textContent = "Saldo inicial del estado de cuenta";
  openingLabel.style.cssText = "display:block;font-weight:600;margin:12px 0 6px";
  const openingBalance = document.createElement("input");
  openingBalance.type = "text";
  openingBalance.inputMode = "decimal";
  openingBalance.placeholder = "Ej. 12500.00";
  openingBalance.style.cssText = "display:block;width:100%;box-sizing:border-box;padding:10px";
  const closingLabel = document.createElement("label");
  closingLabel.textContent = "Saldo final del estado de cuenta";
  closingLabel.style.cssText = "display:block;font-weight:600;margin:12px 0 6px";
  const closingBalance = document.createElement("input");
  closingBalance.type = "text";
  closingBalance.inputMode = "decimal";
  closingBalance.placeholder = "Ej. 14350.00";
  closingBalance.style.cssText = "display:block;width:100%;box-sizing:border-box;padding:10px";
  const fileLabel = document.createElement("label");
  fileLabel.textContent = "Estado de cuenta (.csv)";
  fileLabel.style.cssText = "display:block;font-weight:600;margin:12px 0 6px";
  const file = document.createElement("input");
  file.type = "file";
  file.accept = ".csv,text/csv";
  file.style.cssText = "display:block;width:100%;padding:10px;border:1px dashed #94a3b8;border-radius:8px";
  const importButton = document.createElement("button");
  importButton.className = "button button--primary";
  importButton.textContent = "Importar y conciliar";
  importButton.style.marginTop = "14px";
  const refreshButton = document.createElement("button");
  refreshButton.className = "button button--secondary";
  refreshButton.textContent = "Actualizar cuentas";
  const output = document.createElement("pre");
  output.style.cssText = "white-space:pre-wrap;max-height:180px;overflow:auto;padding:10px;background:#f8fafc;border-radius:8px";
  output.setAttribute("aria-live", "polite");
  const resultsTitle = document.createElement("h3");
  resultsTitle.textContent = "Movimientos importados y coincidencias";
  const results = document.createElement("div");
  results.style.cssText = "display:grid;gap:8px;margin:12px 0";
  results.setAttribute("aria-live", "polite");
  const close = document.createElement("button");
  close.className = "button button--secondary";
  close.textContent = "Cerrar";
  close.style.marginTop = "14px";

  let bankAccounts: BankAccount[] = [];
  let ledgerAccounts: LedgerAccount[] = [];
  let canConfigureMapping = false;
  let activeBatchId = "";

  function button(label: string, action: () => Promise<void>): HTMLButtonElement {
    const control = document.createElement("button");
    control.className = "button button--secondary";
    control.textContent = label;
    control.onclick = async () => {
      control.disabled = true;
      try { await action(); }
      catch (error) { output.textContent = error instanceof Error ? error.message : "La operación no pudo completarse."; }
      finally { control.disabled = false; }
    };
    return control;
  }

  async function api(path: string, method = "GET", body?: unknown): Promise<any> {
    const response = await fetch(base + path, {
      method,
      headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      credentials: "omit",
      cache: "no-store"
    });
    const result = await response.json() as { error?: { message?: string } };
    if (!response.ok) throw new Error(result.error?.message ?? "La operación no pudo completarse.");
    return result;
  }

  function selectedBank(): BankAccount | undefined {
    return bankAccounts.find(account => account.id === bankSelect.value);
  }

  function renderLedgerAccounts(): void {
    ledgerSelect.replaceChildren();
    const placeholder = document.createElement("option");
    placeholder.value = "";
    placeholder.textContent = "Selecciona una cuenta del mayor";
    ledgerSelect.append(placeholder);
    for (const account of ledgerAccounts) {
      const option = document.createElement("option");
      option.value = account.id;
      option.textContent = account.account_code + " · " + account.account_name + " (" + account.account_type + ")";
      ledgerSelect.append(option);
    }
  }

  function renderBankAccounts(preferredId?: string): void {
    bankSelect.replaceChildren();
    for (const account of bankAccounts) {
      const option = document.createElement("option");
      option.value = account.id;
      option.textContent = account.bank_name + " · " + account.account_reference_masked + " · " +
        account.currency_code + " · " + account.verification_status;
      if (account.verification_status !== "verified") option.disabled = true;
      bankSelect.append(option);
    }
    if (preferredId && bankAccounts.some(account => account.id === preferredId)) bankSelect.value = preferredId;
    else if (bankAccounts.length) bankSelect.value = bankAccounts.find(account => account.verification_status === "verified")?.id ?? bankAccounts[0]!.id;
    updateMappingState();
  }

  function updateMappingState(): void {
    const account = selectedBank();
    if (!account) {
      mappingStatus.textContent = "No hay cuentas bancarias para esta entidad legal.";
      importButton.disabled = true;
      saveMapping.disabled = true;
      return;
    }
    if (account.ledger_account_id) ledgerSelect.value = account.ledger_account_id;
    if (account.reference_mode) referenceMode.value = account.reference_mode;
    const ready = account.verification_status === "verified" && Boolean(account.mapping_id);
    mappingStatus.textContent = account.verification_status !== "verified"
      ? "Esta cuenta todavía no está verificada; no se permite importar movimientos."
      : account.mapping_id
        ? "Vinculada a " + (account.account_code ?? "") + " · " + (account.account_name ?? "") +
          " · referencia: " + (account.reference_mode ?? "")
        : "Falta vincular esta cuenta bancaria a una cuenta del mayor.";
    importButton.disabled = !ready;
    saveMapping.disabled = account.verification_status !== "verified" || !canConfigureMapping || !ledgerSelect.value;
  }

  async function refreshAccounts(preferredId?: string): Promise<void> {
    refreshButton.disabled = true;
    try {
      const result = await api("/treasury/bank-accounts?legalEntityId=" + encodeURIComponent(entityId)) as AccountsResponse;
      bankAccounts = result.bankAccounts ?? [];
      ledgerAccounts = result.ledgerAccounts ?? [];
      canConfigureMapping = result.canConfigureMapping === true;
      renderLedgerAccounts();
      renderBankAccounts(preferredId);
      mappingPanel.hidden = !canConfigureMapping;
      if (!canConfigureMapping) mappingStatus.textContent += " El rol actual no puede cambiar la vinculación.";
      if (!bankAccounts.length) mappingStatus.textContent = "No hay cuentas bancarias registradas para esta entidad. Deben existir y estar verificadas antes de importar.";
    } finally {
      refreshButton.disabled = false;
    }
  }

  function renderMovements(batch: BatchResponse): void {
    const movements = batch.movements ?? [];
    results.replaceChildren();
    if (!movements.length) {
      const empty = document.createElement("p");
      empty.textContent = "El lote no contiene movimientos.";
      results.append(empty);
      return;
    }
    for (const movement of movements) {
      const card = document.createElement("section");
      card.style.cssText = "border:1px solid #e2e8f0;border-radius:9px;padding:10px";
      const heading = document.createElement("strong");
      heading.textContent = movement.booking_date + " · " + movement.amount + " " + movement.currency_code;
      const detail = document.createElement("p");
      detail.style.cssText = "margin:5px 0;font-size:13px;color:#475569";
      detail.textContent = movement.description + " · referencia: " + (movement.external_reference ?? "sin referencia") +
        " · estado: " + movement.match_status;
      card.append(heading, detail);
      if (movement.reconciliation_match_id && movement.reconciliation_status === "proposed") {
        const controls = document.createElement("div");
        controls.style.cssText = "display:flex;gap:8px;flex-wrap:wrap;margin-top:8px";
        controls.append(button("Aprobar coincidencia", async () => {
          const updated = await api("/treasury/reconciliation-matches/" + encodeURIComponent(movement.reconciliation_match_id!) ,
            "PATCH", { decision: "approve" });
          output.textContent = updated.message ?? "Coincidencia aprobada.";
          await loadBatch(activeBatchId);
        }));
        controls.append(button("Rechazar coincidencia", async () => {
          const reason = window.prompt("Motivo del rechazo (mínimo 5 caracteres):");
          if (!reason || reason.trim().length < 5) throw new Error("Se requiere un motivo de al menos 5 caracteres.");
          const updated = await api("/treasury/reconciliation-matches/" + encodeURIComponent(movement.reconciliation_match_id!) ,
            "PATCH", { decision: "reject", note: reason.trim() });
          output.textContent = updated.message ?? "Coincidencia rechazada.";
          await loadBatch(activeBatchId);
        }));
        card.append(controls);
      } else if (movement.reconciliation_status === "approved") {
        const approved = document.createElement("p");
        approved.textContent = "Coincidencia aprobada por el contador.";
        approved.style.color = "#166534";
        card.append(approved);
      }
      results.append(card);
    }
  }

  async function loadBatch(batchId: string): Promise<void> {
    if (!batchId) return;
    const result = await api("/treasury/bank-statements/" + encodeURIComponent(batchId)) as BatchResponse;
    renderMovements(result);
  }

  bankSelect.addEventListener("change", updateMappingState);
  ledgerSelect.addEventListener("change", updateMappingState);
  referenceMode.addEventListener("change", updateMappingState);
  close.onclick = () => dialog.close();
  dialog.addEventListener("close", () => dialog.remove());
  refreshButton.onclick = () => { void refreshAccounts(bankSelect.value); };
  saveMapping.onclick = async () => {
    const bank = selectedBank();
    if (!bank || !ledgerSelect.value) { output.textContent = "Selecciona la cuenta bancaria y su cuenta contable."; return; }
    saveMapping.disabled = true;
    output.textContent = "Guardando vinculación...";
    try {
      await api("/treasury/bank-accounts/" + encodeURIComponent(bank.id) + "/ledger-mapping", "POST", {
        ledgerAccountId: ledgerSelect.value,
        referenceMode: referenceMode.value
      });
      output.textContent = "Vinculación guardada. Puedes importar el estado de cuenta.";
      await refreshAccounts(bank.id);
    } catch (error) {
      output.textContent = error instanceof Error ? error.message : "No fue posible guardar la vinculación.";
    } finally {
      saveMapping.disabled = false;
      updateMappingState();
    }
  };
  importButton.onclick = async () => {
    const bank = selectedBank();
    const selectedFile = file.files?.[0];
    if (!bank || !selectedFile) { output.textContent = "Selecciona una cuenta bancaria y un CSV."; return; }
    if (!period.value || !openingBalance.value.trim() || !closingBalance.value.trim()) {
      output.textContent = "Indica el periodo y los saldos inicial y final del estado de cuenta.";
      return;
    }
    if (!selectedFile.name.toLocaleLowerCase("en-US").endsWith(".csv") || selectedFile.size > 2_000_000) {
      output.textContent = "Selecciona un archivo CSV de hasta 2 MB.";
      return;
    }
    importButton.disabled = true;
    output.textContent = "Importando movimientos y comparando contra el libro...";
    try {
      const csvContent = await selectedFile.text();
      const result = await api("/treasury/bank-statements/import-csv", "POST", {
        bankAccountId: bank.id,
        legalEntityId: entityId,
        periodCode: period.value,
        csvContent,
        fileName: selectedFile.name,
        openingBalance: openingBalance.value.trim(),
        closingBalance: closingBalance.value.trim()
      }) as { batchId?: string; importedMovements?: number; proposedMatches?: number; reconciliation?: { counts?: Record<string, number>; requiresReview?: boolean }; duplicate?: boolean; message?: string };
      activeBatchId = result.batchId ?? "";
      output.textContent = (result.message ?? "Importación completada.") + "\n" +
        "Movimientos: " + String(result.importedMovements ?? 0) + "\n" +
        "Coincidencias propuestas: " + String(result.proposedMatches ?? 0) + "\n" +
        "Resumen: " + JSON.stringify(result.reconciliation?.counts ?? {});
      if (activeBatchId) await loadBatch(activeBatchId);
      file.value = "";
    } catch (error) {
      output.textContent = error instanceof Error ? error.message : "No fue posible importar el estado de cuenta.";
    } finally {
      updateMappingState();
    }
  };

  mappingPanel.append(mappingTitle, ledgerLabel, ledgerSelect, referenceLabel, referenceMode, saveMapping);
  dialog.append(title, note, bankLabel, bankSelect, mappingStatus, mappingPanel,
    periodLabel, period, openingLabel, openingBalance, closingLabel, closingBalance,
    fileLabel, file, importButton, refreshButton, output, resultsTitle, results, close);
  document.body.append(dialog);
  dialog.showModal();
  void refreshAccounts();
}
