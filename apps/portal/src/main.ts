import { completeLoginRedirect, currentUser, signIn, signOut } from "./auth";
import {
  getDocument,
  getDocuments,
  getLegalEntities,
  getOrganizations,
  registerDocumentReference,
  type AccountingDocument,
  type DocumentDetail,
  type DocumentFilters,
  type LegalEntity,
  type Organization
} from "./api";
import { apiConfigured, authConfigured, missingConfiguration } from "./config";
import "./styles.css";

const root = document.querySelector<HTMLDivElement>("#app");
if (!root) throw new Error("No existe el contenedor de la aplicación.");

let accessToken = "";
let organizations: Organization[] = [];
let legalEntities: LegalEntity[] = [];
let activeOrganizationId = "";
let activeEntityId = "";
let documents: AccountingDocument[] = [];
let nextCursor: string | null = null;
let hasMore = false;
let loading = false;

function element<K extends keyof HTMLElementTagNameMap>(
  tag: K,
  className?: string,
  text?: string
): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function setMessage(message: string, kind: "info" | "success" | "error" = "info"): void {
  const target = document.querySelector<HTMLDivElement>("#notice");
  if (!target) return;
  target.className = `notice notice--${kind}`;
  target.textContent = message;
  target.hidden = !message;
}

function showLoading(value: boolean): void {
  loading = value;
  const refresh = document.querySelector<HTMLButtonElement>("#refresh-documents");
  const submit = document.querySelector<HTMLButtonElement>("#upload-submit");
  const sourceUrl = document.querySelector<HTMLInputElement>("#source-url")?.value.trim() ?? "";
  const displayName = document.querySelector<HTMLInputElement>("#display-name")?.value.trim() ?? "";
  if (refresh) refresh.disabled = value;
  if (submit) submit.disabled = value || !sourceUrl || !displayName;
}

function renderLogin(message?: string): void {
  root!.innerHTML = `
    <main class="auth-layout">
      <section class="auth-brand">
        <div class="brand-lockup"><span class="brand-mark">N</span><span>NODALTRA</span></div>
        <div class="auth-brand-copy">
          <p class="eyebrow">ACCOUNTING OPERATIONS SYSTEM</p>
          <h1>Tu operación contable.<br><em>Un solo sistema.</em></h1>
          <p>Documentos, revisión y trazabilidad conectados entre despacho y empresa.</p>
        </div>
        <div class="auth-foot">CONTROL · EVIDENCIA · CONFIANZA</div>
      </section>
      <section class="auth-panel">
        <div class="auth-card">
          <span class="status-dot"></span>
          <p class="eyebrow">ACCESO SEGURO</p>
          <h2>Bienvenido</h2>
          <p class="muted">Ingresa con la identidad de tu despacho.</p>
          <div id="login-notice" class="notice notice--error" ${message ? "" : "hidden"}></div>
          <button id="sign-in" class="button button--primary button--wide" ${authConfigured && apiConfigured ? "" : "disabled"}>
            Continuar con acceso seguro <span aria-hidden="true">↗</span>
          </button>
          <p class="fine-print">Autenticación OIDC · Authorization Code + PKCE</p>
        </div>
      </section>
    </main>`;
  const loginNotice = root!.querySelector<HTMLDivElement>("#login-notice");
  if (loginNotice && message) loginNotice.textContent = message;
  root!.querySelector<HTMLButtonElement>("#sign-in")?.addEventListener("click", async () => {
    try { await signIn(); } catch (error) { showLoginError(error); }
  });
  if (!authConfigured || !apiConfigured) {
    const missing = missingConfiguration();
    if (loginNotice) {
      loginNotice.hidden = false;
      loginNotice.textContent = `Falta configurar: ${missing.join(", ")}. El portal está compilado, pero el acceso aún no está conectado.`;
      loginNotice.className = "notice notice--info";
    }
  }
}

function showLoginError(error: unknown): void {
  const target = root!.querySelector<HTMLDivElement>("#login-notice");
  if (!target) return;
  target.hidden = false;
  target.textContent = error instanceof Error ? error.message : "No fue posible iniciar sesión.";
}

function renderAppShell(userLabel: string): void {
  root!.innerHTML = `
    <div class="app-shell">
      <aside class="sidebar">
        <div class="brand-lockup"><span class="brand-mark">N</span><span>NODALTRA</span></div>
        <div class="workspace-label">WORKSPACE</div>
        <div class="nav-group">
          <div class="nav-item nav-item--active"><span>▦</span> Resumen</div>
          <div class="nav-item"><span>▤</span> Documentos <span class="nav-count" id="nav-doc-count">0</span></div>
          <div class="nav-item nav-item--muted"><span>◷</span> Obligaciones <small>próximamente</small></div>
          <div class="nav-item nav-item--muted"><span>⌁</span> Conciliaciones <small>próximamente</small></div>
        </div>
        <div class="sidebar-bottom">
          <div class="secure-note"><span class="status-dot"></span><span>Sesión privada<br><small>Acceso por permisos</small></span></div>
          <div class="user-chip"><span class="avatar">A</span><span id="user-label"></span><button id="sign-out" class="icon-button" title="Cerrar sesión" aria-label="Cerrar sesión">↗</button></div>
        </div>
      </aside>
      <main class="main-panel">
        <header class="topbar">
          <div><span class="breadcrumb">Workspace</span><span class="breadcrumb-separator">/</span><strong>Operación documental</strong></div>
          <div class="topbar-right"><span class="environment-tag"><i></i> Entorno conectado</span><span class="avatar avatar--small">A</span></div>
        </header>
        <section class="page-content">
          <div class="page-heading">
            <div><p class="eyebrow">CONTROL DE OPERACIONES</p><h1>Centro de documentos</h1><p class="muted">Recepción, seguimiento y revisión de expedientes.</p></div>
            <button id="refresh-documents" class="button button--secondary">↻ Actualizar</button>
          </div>
          <div id="notice" class="notice" hidden></div>
          <section class="context-panel">
            <div class="field"><label for="organization-select">Despacho / organización</label><select id="organization-select"></select></div>
            <div class="field"><label for="entity-select">Entidad legal</label><select id="entity-select"><option value="">Todas las entidades</option></select></div>
            <div class="context-meta"><span class="status-dot"></span><span>Datos aislados por organización</span></div>
          </section>
          <section class="metric-grid">
            <article class="metric-card"><span class="metric-label">REFERENCIAS EN ESTA VISTA</span><strong id="metric-total">—</strong><span class="metric-foot">Registros cargados</span></article>
            <article class="metric-card"><span class="metric-label">PENDIENTES</span><strong id="metric-quarantine">—</strong><span class="metric-foot">Pendientes de escaneo y revisión</span></article>
            <article class="metric-card"><span class="metric-label">ACEPTADOS</span><strong id="metric-accepted">—</strong><span class="metric-foot">Según estado registrado</span></article>
            <article class="metric-card metric-card--quiet"><span class="metric-label">ESTADO DEL SISTEMA</span><strong class="metric-live">Conectado</strong><span class="metric-foot">API autenticada</span></article>
          </section>
          <section class="documents-panel">
            <div class="panel-heading"><div><p class="eyebrow">EXPEDIENTES</p><h2>Documentos recibidos</h2><p class="muted">Las referencias quedan pendientes de revisión del despacho.</p></div><span class="count-label" id="document-count">0 elementos</span></div>
            <div class="toolbar">
              <div class="field field--compact"><label for="status-filter">Estado</label><select id="status-filter"><option value="">Todos</option><option value="pending_review">Pendiente de revisión</option><option value="needs_access">Acceso pendiente</option><option value="quarantined">En cuarentena (archivo heredado)</option><option value="accepted">Aceptados</option><option value="rejected">Rechazados</option><option value="archived">Archivados</option></select></div>
              <div class="field field--compact"><label for="type-filter">Tipo</label><select id="type-filter"><option value="">Todos los tipos</option><option value="invoice">Factura</option><option value="receipt">Recibo</option><option value="bank_statement">Estado de cuenta</option><option value="payroll_support">Soporte de nómina</option><option value="contract">Contrato</option><option value="other">Otro</option><option value="unclassified">Sin clasificar</option></select></div>
              <div class="toolbar-spacer"></div>
              <form id="upload-form" class="upload-form">
                <input id="source-url" name="sourceUrl" type="url" placeholder="Enlace privado de Drive, OneDrive, SharePoint, Dropbox o Box" aria-label="Enlace privado del documento" required />
                <input id="display-name" name="displayName" type="text" maxlength="180" placeholder="Nombre del documento" aria-label="Nombre del documento" required />
                <select id="upload-entity" aria-label="Entidad legal para el documento"><option value="">Entidad sin especificar</option></select>
                <select id="upload-type" aria-label="Tipo de documento"><option value="unclassified">Sin clasificar</option><option value="invoice">Factura</option><option value="receipt">Recibo</option><option value="bank_statement">Estado de cuenta</option><option value="payroll_support">Soporte de nómina</option><option value="contract">Contrato</option><option value="other">Otro</option></select>
                <button id="upload-submit" class="button button--secondary" type="submit" disabled>Registrar referencia</button>
              </form>
            </div>
            <div id="selected-file" class="selected-file" hidden></div>
            <p class="storage-note">Sin almacenamiento propio: el archivo permanece en el repositorio del cliente. Comparte el enlace solo con usuarios autorizados; evita enlaces públicos o de “cualquiera con el enlace”.
            <div class="table-wrap">
              <table><thead><tr><th>DOCUMENTO</th><th>TIPO</th><th>ENTIDAD</th><th>ESTADO</th><th>RECIBIDO</th><th></th></tr></thead><tbody id="document-rows"></tbody></table>
            </div>
            <div class="empty-state" id="empty-state" hidden><span>▤</span><strong>No hay documentos en esta vista</strong><p>Las referencias registradas por la empresa aparecerán aquí.</p></div>
            <div class="table-footer"><span id="pagination-label">Mostrando 0 elementos</span><button id="load-more" class="button button--secondary button--small" hidden>Ver más</button></div>
          </section>
          <p class="compliance-note">Accountant OS registra referencias a archivos gestionados por el cliente. No copia, almacena, descarga ni escanea esos archivos; el contador debe verificar que su acceso esté autorizado.</p>
        </section>
      </main>
      <aside class="detail-drawer" id="detail-drawer" aria-hidden="true">
        <div class="drawer-head"><div><p class="eyebrow">REGISTRO DOCUMENTAL</p><h2>Detalle</h2></div><button class="icon-button" id="close-detail" aria-label="Cerrar detalle">×</button></div>
        <div id="detail-content" class="drawer-content"><p class="muted">Selecciona un documento para consultar su estado.</p></div>
      </aside>
    </div>`;

  const label = root!.querySelector<HTMLSpanElement>("#user-label");
  if (label) label.textContent = userLabel;
  root!.querySelector<HTMLButtonElement>("#sign-out")?.addEventListener("click", async () => {
    try { await signOut(); } catch (error) { setMessage(errorMessage(error), "error"); }
  });
  root!.querySelector<HTMLButtonElement>("#refresh-documents")?.addEventListener("click", () => void loadDocuments(false));
  root!.querySelector<HTMLButtonElement>("#close-detail")?.addEventListener("click", closeDetail);
  root!.querySelector<HTMLSelectElement>("#organization-select")?.addEventListener("change", (event) => {
    activeOrganizationId = (event.currentTarget as HTMLSelectElement).value;
    void loadOrganization();
  });
  root!.querySelector<HTMLSelectElement>("#entity-select")?.addEventListener("change", (event) => {
    activeEntityId = (event.currentTarget as HTMLSelectElement).value;
    void loadDocuments(false);
  });
  root!.querySelector<HTMLSelectElement>("#status-filter")?.addEventListener("change", () => void loadDocuments(false));
  root!.querySelector<HTMLSelectElement>("#type-filter")?.addEventListener("change", () => void loadDocuments(false));
  root!.querySelector<HTMLButtonElement>("#load-more")?.addEventListener("click", () => void loadDocuments(true));
  root!.querySelector<HTMLInputElement>("#source-url")?.addEventListener("input", onSourceUrlChanged);
  root!.querySelector<HTMLInputElement>("#display-name")?.addEventListener("input", onSourceUrlChanged);
  root!.querySelector<HTMLFormElement>("#upload-form")?.addEventListener("submit", onRegisterReference);
}

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : "Ocurrió un error inesperado.";
}

function fillSelect(select: HTMLSelectElement, values: Array<{ value: string; label: string }>, placeholder: string): void {
  select.replaceChildren();
  const empty = element("option", undefined, placeholder);
  empty.value = "";
  select.append(empty);
  for (const item of values) {
    const option = element("option", undefined, item.label);
    option.value = item.value;
    select.append(option);
  }
}

async function loadOrganizations(): Promise<void> {
  organizations = await getOrganizations(accessToken);
  const select = root!.querySelector<HTMLSelectElement>("#organization-select");
  if (!select) return;
  fillSelect(select, organizations.map((org) => ({ value: org.id, label: org.name })), "Selecciona una organización");
  if (!organizations.length) {
    setMessage("Tu identidad aún no tiene una membresía activa en Accountant OS. Un administrador del despacho debe asignarte acceso.", "info");
    return;
  }
  activeOrganizationId = organizations[0]!.id;
  select.value = activeOrganizationId;
  await loadOrganization();
}

async function loadOrganization(): Promise<void> {
  if (!activeOrganizationId) return;
  try {
    setMessage("Cargando información de la organización…");
    const [entities] = await Promise.all([
      getLegalEntities(accessToken, activeOrganizationId)
    ]);
    legalEntities = entities;
    activeEntityId = "";
    const entityOptions = legalEntities.map((entity) => ({ value: entity.id, label: entity.legal_name }));
    const entitySelect = root!.querySelector<HTMLSelectElement>("#entity-select");
    const uploadEntity = root!.querySelector<HTMLSelectElement>("#upload-entity");
    if (entitySelect) fillSelect(entitySelect, entityOptions, "Todas las entidades");
    if (uploadEntity) fillSelect(uploadEntity, entityOptions, "Entidad sin especificar");
    await loadDocuments(false);
    setMessage("");
  } catch (error) {
    setMessage(errorMessage(error), "error");
  }
}

function filters(cursor: string | null): DocumentFilters {
  return {
    status: root!.querySelector<HTMLSelectElement>("#status-filter")?.value ?? "",
    documentType: root!.querySelector<HTMLSelectElement>("#type-filter")?.value ?? "",
    legalEntityId: activeEntityId,
    cursor
  };
}

async function loadDocuments(append: boolean): Promise<void> {
  if (!activeOrganizationId || loading) return;
  showLoading(true);
  try {
    const page = await getDocuments(accessToken, activeOrganizationId, filters(append ? nextCursor : null));
    documents = append ? [...documents, ...page.documents] : page.documents;
    nextCursor = page.pagination.nextCursor;
    hasMore = page.pagination.hasMore;
    renderDocumentRows();
    setMessage("");
  } catch (error) {
    setMessage(errorMessage(error), "error");
  } finally {
    showLoading(false);
  }
}

function statusLabel(status: string): string {
  const labels: Record<string, string> = {
    quarantined: "En cuarentena",
    pending_review: "Pendiente de revisión",
    needs_access: "Acceso pendiente",
    accepted: "Aceptado",
    rejected: "Rechazado",
    archived: "Archivado"
  };
  return labels[status] ?? status;
}

function providerLabel(provider: string | null): string {
  const labels: Record<string, string> = {
    google_drive: "Google Drive",
    microsoft_onedrive: "OneDrive",
    microsoft_sharepoint: "SharePoint",
    dropbox: "Dropbox",
    box: "Box"
  };
  return provider ? (labels[provider] ?? provider) : "Archivo gestionado por plataforma";
}

function typeLabel(type: string): string {
  const labels: Record<string, string> = {
    unclassified: "Sin clasificar",
    invoice: "Factura",
    receipt: "Recibo",
    bank_statement: "Estado de cuenta",
    payroll_support: "Soporte de nómina",
    contract: "Contrato",
    other: "Otro"
  };
  return labels[type] ?? type;
}

function dateLabel(value: string): string {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "—" : new Intl.DateTimeFormat("es-MX", { dateStyle: "medium" }).format(date);
}

function entityName(id: string | null): string {
  if (!id) return "Sin asignar";
  return legalEntities.find((entity) => entity.id === id)?.legal_name ?? "Entidad";
}

function renderDocumentRows(): void {
  const body = root!.querySelector<HTMLTableSectionElement>("#document-rows");
  if (!body) return;
  body.replaceChildren();

  for (const doc of documents) {
    const row = element("tr");
    row.dataset.documentId = doc.id;
    row.className = "document-row";
    const nameCell = element("td");
    const name = element("button", "document-name", doc.originalFilename || "Documento sin nombre");
    name.type = "button";
    name.dataset.documentId = doc.id;
    const subLabel = doc.storageMode === "customer_managed"
      ? `${providerLabel(doc.sourceProvider)} · Archivo en almacenamiento del cliente`
      : `${doc.mimeType} · ${formatBytes(doc.byteLength)}`;
    const sub = element("span", "document-sub", subLabel);
    nameCell.append(name, sub);
    const typeCell = element("td", undefined, typeLabel(doc.documentType));
    const entityCell = element("td", undefined, entityName(doc.legalEntityId));
    const statusCell = element("td");
    statusCell.append(element("span", `status-pill status-pill--${doc.status}`, statusLabel(doc.status)));
    const dateCell = element("td", undefined, dateLabel(doc.receivedAt));
    const actionCell = element("td");
    const action = element("button", "row-action", "Ver →");
    action.type = "button";
    action.dataset.documentId = doc.id;
    actionCell.append(action);
    row.append(nameCell, typeCell, entityCell, statusCell, dateCell, actionCell);
    row.addEventListener("click", () => void openDetail(doc.id));
    body.append(row);
  }

  const empty = root!.querySelector<HTMLDivElement>("#empty-state");
  if (empty) empty.hidden = documents.length > 0;
  const total = root!.querySelector<HTMLElement>("#metric-total");
  const quarantine = root!.querySelector<HTMLElement>("#metric-quarantine");
  const accepted = root!.querySelector<HTMLElement>("#metric-accepted");
  const count = root!.querySelector<HTMLElement>("#document-count");
  const pagination = root!.querySelector<HTMLElement>("#pagination-label");
  const navCount = root!.querySelector<HTMLElement>("#nav-doc-count");
  const more = root!.querySelector<HTMLButtonElement>("#load-more");
  if (total) total.textContent = String(documents.length);
  if (quarantine) quarantine.textContent = String(documents.filter((doc) => doc.status === "pending_review" || doc.status === "needs_access" || doc.status === "quarantined").length);
  if (accepted) accepted.textContent = String(documents.filter((doc) => doc.status === "accepted").length);
  if (count) count.textContent = `${documents.length} elementos`;
  if (pagination) pagination.textContent = `Mostrando ${documents.length} registros`;
  if (navCount) navCount.textContent = String(documents.length);
  if (more) more.hidden = !hasMore;
}

function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) return "—";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

async function openDetail(documentId: string): Promise<void> {
  try {
    const detail = await getDocument(accessToken, activeOrganizationId, documentId);
    renderDetail(detail);
  } catch (error) {
    setMessage(errorMessage(error), "error");
  }
}

function renderDetail(doc: DocumentDetail): void {
  const drawer = root!.querySelector<HTMLElement>("#detail-drawer");
  const content = root!.querySelector<HTMLDivElement>("#detail-content");
  if (!drawer || !content) return;
  content.replaceChildren();
  const status = element("span", `status-pill status-pill--${doc.status}`, statusLabel(doc.status));
  const title = element("h3", "detail-title", doc.originalFilename || "Documento sin nombre");
  const description = element(
    "p",
    "muted",
    doc.storageMode === "customer_managed"
      ? "Referencia externa. Accountant OS no almacena, copia, descarga ni escanea el archivo."
      : "Metadatos y estado de un archivo almacenado en la plataforma."
  );
  content.append(status, title, description);

  const fields: Array<[string, string]> = [
    ["Tipo", typeLabel(doc.documentType)],
    ["Entidad legal", entityName(doc.legalEntityId)],
    ["Estado de revisión", statusLabel(doc.status)],
    ["Origen", doc.storageMode === "customer_managed" ? providerLabel(doc.sourceProvider) : "Almacenamiento de plataforma"],
    ["Estado de escaneo", doc.scanStatus === "not_applicable" ? "No aplica: el archivo permanece fuera de NODALTRA" : doc.scanStatus],
    ["Formato", doc.mimeType],
    ["Tamaño", doc.storageMode === "customer_managed" ? "No transferido" : formatBytes(doc.byteLength)],
    ["Fecha de registro", dateLabel(doc.receivedAt)],
    ["SHA-256", doc.sha256 ?? "No calculado por NODALTRA"]
  ];
  const list = element("dl", "detail-list");
  for (const [label, value] of fields) {
    const wrapper = element("div");
    wrapper.append(element("dt", undefined, label), element("dd", undefined, value));
    list.append(wrapper);
  }
  content.append(list);
  if (doc.sourceUrl) {
    const warning = element("p", "storage-note", "Este enlace puede conceder acceso al archivo. Confirma que el proveedor lo restringe a las personas invitadas.");
    const sourceLink = element("a", "external-source-link", "Abrir archivo en el repositorio del cliente ↗");
    sourceLink.href = doc.sourceUrl;
    sourceLink.target = "_blank";
    sourceLink.rel = "noopener noreferrer";
    sourceLink.referrerPolicy = "no-referrer";
    content.append(warning, sourceLink);
  }
  drawer.classList.add("detail-drawer--open");
  drawer.setAttribute("aria-hidden", "false");
}

function closeDetail(): void {
  const drawer = root!.querySelector<HTMLElement>("#detail-drawer");
  drawer?.classList.remove("detail-drawer--open");
  drawer?.setAttribute("aria-hidden", "true");
}

function onSourceUrlChanged(): void {
  const urlInput = root!.querySelector<HTMLInputElement>("#source-url");
  const nameInput = root!.querySelector<HTMLInputElement>("#display-name");
  const submit = root!.querySelector<HTMLButtonElement>("#upload-submit");
  const selected = root!.querySelector<HTMLDivElement>("#selected-file");
  const urlValue = urlInput?.value.trim() ?? "";
  const nameValue = nameInput?.value.trim() ?? "";
  let validUrl = false;
  try {
    const parsed = new URL(urlValue);
    validUrl = parsed.protocol === "https:" && Boolean(parsed.hostname);
  } catch {
    validUrl = false;
  }
  if (selected) {
    selected.hidden = !urlValue;
    selected.textContent = urlValue
      ? "No se transferirá el archivo. Solo se registrarán el enlace y sus metadatos."
      : "";
  }
  if (submit) submit.disabled = loading || !validUrl || !nameValue || nameValue.length > 180;
}

async function onRegisterReference(event: SubmitEvent): Promise<void> {
  event.preventDefault();
  if (!activeOrganizationId) return;
  const sourceUrl = root!.querySelector<HTMLInputElement>("#source-url")?.value.trim() ?? "";
  const displayName = root!.querySelector<HTMLInputElement>("#display-name")?.value.trim() ?? "";
  const legalEntityId = root!.querySelector<HTMLSelectElement>("#upload-entity")?.value ?? "";
  const documentType = root!.querySelector<HTMLSelectElement>("#upload-type")?.value ?? "unclassified";
  if (!sourceUrl || !displayName) return;

  showLoading(true);
  try {
    const result = await registerDocumentReference(accessToken, activeOrganizationId, {
      sourceUrl,
      displayName,
      legalEntityId,
      documentType
    });
    setMessage(
      `Referencia registrada: ${result.documentId}. El archivo sigue en ${providerLabel(result.sourceProvider)} y no fue copiado a NODALTRA.`,
      "success"
    );
    root!.querySelector<HTMLInputElement>("#source-url")!.value = "";
    root!.querySelector<HTMLInputElement>("#display-name")!.value = "";
    const selected = root!.querySelector<HTMLDivElement>("#selected-file");
    if (selected) selected.hidden = true;
    showLoading(false);
    await loadDocuments(false);
  } catch (error) {
    setMessage(errorMessage(error), "error");
  } finally {
    showLoading(false);
    onSourceUrlChanged();
  }
}

async function boot(): Promise<void> {
  try {
    await completeLoginRedirect();
    if (!authConfigured || !apiConfigured) {
      renderLogin();
      return;
    }
    const user = await currentUser();
    if (!user?.access_token) {
      renderLogin();
      return;
    }
    accessToken = user.access_token;
    const userLabel = user.profile.email ?? user.profile.name ?? user.profile.sub ?? "Usuario";
    renderAppShell(userLabel);
    await loadOrganizations();
  } catch (error) {
    renderLogin(errorMessage(error));
  }
}

void boot();
