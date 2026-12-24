import { openReconciliationPreview } from "./reconciliation-preview";
import { completeLoginRedirect, currentUser, signIn, signOut } from "./auth";
import {
  getDocument,
  getDocuments,
  getLegalEntities,
  getOrganizations,
  registerDocumentReference,
  createClientInvitation,
  acceptClientInvitation,
  getClientTasks,
  reviewClientTask,
  getInAppNotifications,
  markInAppNotificationRead,
  type InAppNotification,
  type ClientTask,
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
let clientTasks: ClientTask[] = [];
let inAppNotifications: InAppNotification[] = [];
let unreadNotificationCount = 0;
let activeOrganizationRole = "";
let invitationAcceptedNotice = "";
const pendingInviteKey = "nodaltra:pending-client-invite";
const inviteFromUrl = new URLSearchParams(window.location.search).get("invite");
if (inviteFromUrl && /^[0-9a-f]{64}$/i.test(inviteFromUrl)) {
  window.sessionStorage.setItem(pendingInviteKey, inviteFromUrl);
  window.history.replaceState({}, document.title, window.location.pathname);
}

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
  const taskId = root!.querySelector<HTMLSelectElement>("#task-select")?.value ?? "";
  if (submit) submit.disabled = value || !sourceUrl || !displayName || (isClientPortal() && !taskId);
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
          <p class="muted">${window.sessionStorage.getItem(pendingInviteKey) ? "Te han invitado a un espacio privado de cliente. Entra con el correo exacto al que se envió la invitación." : "Ingresa con la identidad autorizada para tu despacho o empresa."}</p>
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
          <button id="open-reconciliation" class="nav-item" type="button"><span>⌁</span> Conciliación · vista previa</button>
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
          <section class="documents-panel notifications-panel" id="notifications-panel" aria-live="polite">
            <div class="panel-heading">
              <div><p class="eyebrow">SEGUIMIENTO AUTOMÁTICO</p><h2>Centro de alertas</h2><p class="muted">Recordatorios de vencimiento y entregas pendientes de revisión.</p></div>
              <button id="refresh-notifications" class="button button--secondary">↻ Actualizar alertas</button>
            </div>
            <div class="notification-summary"><strong id="notification-unread-count">0 sin leer</strong><span>Alertas internas · sin envío externo configurado</span></div>
            <div id="notification-list" class="notification-list"></div>
            <div id="notification-empty" class="empty-state" hidden><span>✓</span><strong>Todo al día</strong><p>Cuando haya un vencimiento o una revisión pendiente, aparecerá aquí.</p></div>
          </section>

          <section class="documents-panel invite-panel" id="client-invite-panel" hidden>
            <div class="panel-heading"><div><p class="eyebrow">ALTA DE CLIENTE</p><h2>Invitar por un enlace</h2><p class="muted">Un clic crea el acceso privado y una lista inicial de documentos pendientes.</p></div><span class="count-label">7 solicitudes iniciales</span></div>
            <form id="client-invite-form" class="invite-form">
              <div class="field"><label for="client-invite-email">Correo del cliente</label><input id="client-invite-email" type="email" autocomplete="email" maxlength="254" placeholder="cliente@empresa.com" required /></div>
              <div class="field"><label for="client-invite-entity">Entidad legal</label><select id="client-invite-entity" required><option value="">Selecciona una entidad</option></select></div>
              <button class="button button--primary" id="client-invite-submit" type="submit">Crear invitación ↗</button>
            </form>
            <div id="client-invite-result" class="invite-result" hidden></div>
          </section>

          <section class="documents-panel tasks-panel" id="client-tasks-panel">
            <div class="panel-heading"><div><p class="eyebrow">FLUJO DE TRABAJO</p><h2 id="client-tasks-title">Solicitudes y pendientes</h2><p class="muted" id="client-tasks-subtitle">El cliente y el despacho trabajan sobre la misma lista.</p></div><button id="refresh-client-tasks" class="button button--secondary">↻ Actualizar</button></div>
            <div id="client-task-list" class="client-task-list"></div>
            <div id="client-task-empty" class="empty-state" hidden><span>✓</span><strong>No hay solicitudes pendientes</strong><p>Las nuevas solicitudes aparecerán aquí.</p></div>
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
                <select id="task-select" aria-label="Solicitud que se está atendiendo"><option value="">Selecciona una solicitud (opcional)</option></select>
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

  root!.querySelector<HTMLButtonElement>("#open-reconciliation")?.addEventListener("click", () => openReconciliationPreview(accessToken, activeOrganizationId, activeEntityId));
  const label = root!.querySelector<HTMLSpanElement>("#user-label");
  if (label) label.textContent = userLabel;
  root!.querySelector<HTMLButtonElement>("#sign-out")?.addEventListener("click", async () => {
    try { await signOut(); } catch (error) { setMessage(errorMessage(error), "error"); }
  });
  root!.querySelector<HTMLButtonElement>("#refresh-documents")?.addEventListener("click", () => void loadDocuments(false));
  root!.querySelector<HTMLButtonElement>("#refresh-client-tasks")?.addEventListener("click", () => void loadClientTasks());
  root!.querySelector<HTMLButtonElement>("#refresh-notifications")?.addEventListener("click", () => void loadInAppNotifications(true));
  root!.querySelector<HTMLFormElement>("#client-invite-form")?.addEventListener("submit", onCreateClientInvitation);
  root!.querySelector<HTMLSelectElement>("#task-select")?.addEventListener("change", onTaskSelected);
  root!.querySelector<HTMLButtonElement>("#close-detail")?.addEventListener("click", closeDetail);
  root!.querySelector<HTMLSelectElement>("#organization-select")?.addEventListener("change", (event) => {
    activeOrganizationId = (event.currentTarget as HTMLSelectElement).value;
    activeOrganizationRole = organizations.find((org) => org.id === activeOrganizationId)?.role ?? "";
    configureRoleVisibility();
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
  activeOrganizationRole = organizations[0]!.role;
  select.value = activeOrganizationId;
  configureRoleVisibility();
  await loadOrganization();
}

async function loadOrganization(): Promise<void> {
  if (!activeOrganizationId) return;
  inAppNotifications = [];
  unreadNotificationCount = 0;
  renderInAppNotifications();
  try {
    setMessage("Cargando información de la organización…");
    const [entities] = await Promise.all([
      getLegalEntities(accessToken, activeOrganizationId)
    ]);
    legalEntities = entities;
    activeEntityId = isClientPortal() && entities.length === 1 ? entities[0]!.id : "";
    const entityOptions = legalEntities.map((entity) => ({ value: entity.id, label: entity.legal_name }));
    const entitySelect = root!.querySelector<HTMLSelectElement>("#entity-select");
    const uploadEntity = root!.querySelector<HTMLSelectElement>("#upload-entity");
    if (entitySelect) fillSelect(entitySelect, entityOptions, "Todas las entidades");
    if (uploadEntity) fillSelect(uploadEntity, entityOptions, isClientPortal() ? "Entidad asignada" : "Entidad sin especificar");
    if (isClientPortal() && uploadEntity && entities.length === 1) {
      uploadEntity.value = entities[0]!.id;
      uploadEntity.disabled = true;
    } else if (uploadEntity) {
      uploadEntity.disabled = false;
    }
    const inviteEntity = root!.querySelector<HTMLSelectElement>("#client-invite-entity");
    if (inviteEntity) fillSelect(inviteEntity, entityOptions, "Selecciona una entidad");
    await Promise.all([loadDocuments(false), loadClientTasks(), loadInAppNotifications()]);
    const welcomeNotice = invitationAcceptedNotice;
    invitationAcceptedNotice = "";
    setMessage(welcomeNotice, welcomeNotice ? "success" : "info");
  } catch (error) {
    setMessage(errorMessage(error), "error");
  }
}

function isClientPortal(): boolean {
  return activeOrganizationRole === "client_portal";
}

function canManageClientTasks(): boolean {
  return ["owner", "admin", "accountant", "reviewer"].includes(activeOrganizationRole);
}

function configureRoleVisibility(): void {
  const invitePanel = root!.querySelector<HTMLElement>("#client-invite-panel");
  if (invitePanel) invitePanel.hidden = !["owner", "admin", "accountant"].includes(activeOrganizationRole);
  const taskTitle = root!.querySelector<HTMLElement>("#client-tasks-title");
  const taskSubtitle = root!.querySelector<HTMLElement>("#client-tasks-subtitle");
  if (taskTitle) taskTitle.textContent = isClientPortal() ? "Tu lista de documentos" : "Solicitudes y pendientes de clientes";
  if (taskSubtitle) taskSubtitle.textContent = isClientPortal()
    ? "Comparte cada documento desde tu propio Drive o OneDrive. No necesitas enviarlo por correo."
    : "Revisa lo recibido y solicita correcciones sin perseguir archivos por mensajes.";
  const taskSelect = root!.querySelector<HTMLSelectElement>("#task-select");
  if (taskSelect) taskSelect.required = isClientPortal();
}

function filters(cursor: string | null): DocumentFilters {
  return {
    status: root!.querySelector<HTMLSelectElement>("#status-filter")?.value ?? "",
    documentType: root!.querySelector<HTMLSelectElement>("#type-filter")?.value ?? "",
    legalEntityId: activeEntityId,
    cursor
  };
}

async function loadInAppNotifications(showError = false): Promise<void> {
  if (!activeOrganizationId) return;
  try {
    const inbox = await getInAppNotifications(accessToken, activeOrganizationId);
    inAppNotifications = inbox.notifications;
    unreadNotificationCount = inbox.unreadCount;
    renderInAppNotifications();
  } catch (error) {
    if (showError) setMessage(errorMessage(error), "error");
  }
}

function renderInAppNotifications(): void {
  const list = root!.querySelector<HTMLDivElement>("#notification-list");
  const empty = root!.querySelector<HTMLDivElement>("#notification-empty");
  const unreadLabel = root!.querySelector<HTMLElement>("#notification-unread-count");
  if (!list) return;
  list.replaceChildren();
  if (empty) empty.hidden = inAppNotifications.length > 0;
  if (unreadLabel) unreadLabel.textContent = `${unreadNotificationCount} sin leer`;

  const priorityLabels: Record<string,string> = {
    low: "Baja",
    normal: "Normal",
    high: "Alta",
    urgent: "Urgente"
  };
  for (const notification of inAppNotifications) {
    const card = element("article", `notification-card ${notification.read_at ? "notification-card--read" : "notification-card--unread"}`);
    const main = element("div", "notification-main");
    const heading = element("div", "notification-heading");
    heading.append(element("strong", "notification-title", notification.title));
    heading.append(element("span", `notification-priority notification-priority--${notification.priority}`, priorityLabels[notification.priority] ?? notification.priority));
    main.append(heading);
    main.append(element("p", "notification-body", notification.body));
    main.append(element("small", "notification-meta", dateLabel(notification.created_at)));
    const actions = element("div", "notification-actions");
    if (!notification.read_at) {
      const read = element("button", "button button--secondary button--small", "Marcar como leída");
      read.type = "button";
      read.addEventListener("click", () => void onMarkNotificationRead(notification.id));
      actions.append(read);
    } else {
      actions.append(element("span", "notification-read-label", "Leída"));
    }
    card.append(main, actions);
    list.append(card);
  }
}

async function onMarkNotificationRead(notificationId: string): Promise<void> {
  try {
    await markInAppNotificationRead(accessToken, activeOrganizationId, notificationId);
    await loadInAppNotifications();
  } catch (error) {
    setMessage(errorMessage(error), "error");
  }
}

async function loadClientTasks(): Promise<void> {
  if (!activeOrganizationId) return;
  try {
    clientTasks = await getClientTasks(accessToken, activeOrganizationId);
    renderClientTasks();
    const taskSelect = root!.querySelector<HTMLSelectElement>("#task-select");
    if (taskSelect) {
      const openTasks = clientTasks.filter((task) => task.status === "requested" || task.status === "needs_correction");
      fillSelect(taskSelect, openTasks.map((task) => ({ value: task.id, label: task.title })), isClientPortal() ? "Selecciona el documento solicitado" : "Vincular a una solicitud (opcional)");
      if (isClientPortal() && openTasks.length === 1) taskSelect.value = openTasks[0]!.id;
      onTaskSelected();
    }
  } catch (error) {
    clientTasks = [];
    renderClientTasks();
    const taskSelect = root!.querySelector<HTMLSelectElement>("#task-select");
    if (taskSelect) fillSelect(taskSelect, [], isClientPortal() ? "No hay solicitudes disponibles" : "Vincular a una solicitud (opcional)");
    if (isClientPortal()) setMessage(errorMessage(error), "error");
  }
}

function renderClientTasks(): void {
  const list = root!.querySelector<HTMLDivElement>("#client-task-list");
  const empty = root!.querySelector<HTMLDivElement>("#client-task-empty");
  if (!list) return;
  list.replaceChildren();
  if (empty) empty.hidden = clientTasks.length > 0;
  for (const task of clientTasks) {
    const card = element("article", "client-task-card");
    const main = element("div", "client-task-main");
    main.append(element("strong", "client-task-title", task.title));
    main.append(element("p", "client-task-description", task.description));
    const metadata = [typeLabel(task.document_type), task.due_at ? `Vence ${dateLabel(task.due_at)}` : "", task.client_email ?? ""].filter(Boolean).join(" · ");
    main.append(element("small", "client-task-meta", metadata));
    if (task.response_note) main.append(element("p", "client-task-note", `Observación del despacho: ${task.response_note}`));
    const side = element("div", "client-task-side");
    const labels: Record<string,string> = {
      requested: "Pendiente del cliente",
      submitted: "Recibido · En revisión",
      accepted: "Aceptado",
      needs_correction: "Requiere corrección",
      waived: "No aplica"
    };
    side.append(element("span", `status-pill status-pill--${task.status}`, labels[task.status] ?? task.status));
    if (canManageClientTasks() && (task.status === "submitted" || task.status === "needs_correction")) {
      const actions = element("div", "client-task-actions");
      const accept = element("button", "button button--primary button--small", "Aceptar");
      accept.type = "button";
      accept.addEventListener("click", () => void onReviewClientTask(task.id, "accept"));
      const correction = element("button", "button button--secondary button--small", "Solicitar corrección");
      correction.type = "button";
      correction.addEventListener("click", () => void onReviewClientTask(task.id, "request_correction"));
      actions.append(accept, correction);
      side.append(actions);
    }
    card.append(main, side);
    list.append(card);
  }
}

async function onReviewClientTask(taskId: string, decision: "accept" | "request_correction"): Promise<void> {
  let note: string | undefined;
  if (decision === "request_correction") {
    const correctionNote = window.prompt("Explica qué debe corregir el cliente:");
    if (correctionNote === null) return;
    if (correctionNote.trim().length < 5) {
      setMessage("La observación debe explicar qué falta o qué debe corregirse (mínimo 5 caracteres).", "error");
      return;
    }
    note = correctionNote.trim();
  }
  try {
    await reviewClientTask(accessToken, activeOrganizationId, taskId, decision, note);
    setMessage(decision === "accept" ? "Documento aceptado. La solicitud quedó cerrada." : "Corrección solicitada. El cliente verá la observación en su portal.", "success");
    await loadClientTasks();
  } catch (error) {
    setMessage(errorMessage(error), "error");
  }
}

async function onCreateClientInvitation(event: SubmitEvent): Promise<void> {
  event.preventDefault();
  const email = root!.querySelector<HTMLInputElement>("#client-invite-email")?.value.trim() ?? "";
  const legalEntityId = root!.querySelector<HTMLSelectElement>("#client-invite-entity")?.value ?? "";
  if (!email || !legalEntityId) return;
  const submit = root!.querySelector<HTMLButtonElement>("#client-invite-submit");
  if (submit) submit.disabled = true;
  try {
    const invitation = await createClientInvitation(accessToken, activeOrganizationId, { email, legalEntityId });
    const link = `${window.location.origin}/?invite=${encodeURIComponent(invitation.invitationToken)}`;
    const result = root!.querySelector<HTMLDivElement>("#client-invite-result");
    if (result) {
      result.replaceChildren();
      result.hidden = false;
      result.append(element("strong", undefined, "Invitación lista para compartir"));
      result.append(element("p", "muted", `Envíala a ${invitation.email}. El enlace vence el ${dateLabel(invitation.expiresAt)} y solo se acepta con ese correo verificado.`));
      const linkInput = element("input", "invite-link-input") as HTMLInputElement;
      linkInput.type = "url";
      linkInput.readOnly = true;
      linkInput.value = link;
      linkInput.setAttribute("aria-label", "Enlace de invitación de un solo uso");
      const controls = element("div", "invite-actions");
      const copy = element("button", "button button--secondary", "Copiar enlace");
      copy.type = "button";
      copy.addEventListener("click", async () => {
        try {
          await navigator.clipboard.writeText(link);
          setMessage("Enlace copiado. Compártelo únicamente con el correo invitado.", "success");
        } catch {
          linkInput.focus();
          linkInput.select();
          setMessage("Seleccionamos el enlace para que lo copies manualmente.", "info");
        }
      });
      const message = `Hola. Te comparto tu acceso seguro a Accountant OS para ${legalEntities.find((entity) => entity.id === legalEntityId)?.legal_name ?? "tu empresa"}. Abre este enlace y entra con ${invitation.email}: ${link}`;
      const whatsapp = element("a", "button button--primary", "Compartir por WhatsApp ↗") as HTMLAnchorElement;
      whatsapp.href = `https://wa.me/?text=${encodeURIComponent(message)}`;
      whatsapp.target = "_blank";
      whatsapp.rel = "noopener noreferrer";
      controls.append(copy, whatsapp);
      result.append(linkInput, controls, element("p", "storage-note", "El enlace es de un solo uso. No lo publiques ni lo reenvíes a otra dirección."));
    }
    root!.querySelector<HTMLInputElement>("#client-invite-email")!.value = "";
    setMessage("Invitación creada. Copia el enlace o compártelo por WhatsApp; todavía no hay envío automático de correo.", "success");
    await loadClientTasks();
  } catch (error) {
    setMessage(errorMessage(error), "error");
  } finally {
    if (submit) submit.disabled = false;
  }
}

function onTaskSelected(): void {
  const select = root!.querySelector<HTMLSelectElement>("#task-select");
  const task = clientTasks.find((item) => item.id === select?.value);
  if (!task) {
    onSourceUrlChanged();
    return;
  }
  const entity = root!.querySelector<HTMLSelectElement>("#upload-entity");
  const type = root!.querySelector<HTMLSelectElement>("#upload-type");
  if (entity) entity.value = task.legal_entity_id;
  if (type) type.value = task.document_type;
  onSourceUrlChanged();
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
  const taskId = root!.querySelector<HTMLSelectElement>("#task-select")?.value ?? "";
  if (submit) submit.disabled = loading || !validUrl || !nameValue || nameValue.length > 180 || (isClientPortal() && !taskId);
}

async function onRegisterReference(event: SubmitEvent): Promise<void> {
  event.preventDefault();
  if (!activeOrganizationId) return;
  const sourceUrl = root!.querySelector<HTMLInputElement>("#source-url")?.value.trim() ?? "";
  const displayName = root!.querySelector<HTMLInputElement>("#display-name")?.value.trim() ?? "";
  const legalEntityId = root!.querySelector<HTMLSelectElement>("#upload-entity")?.value ?? "";
  const documentType = root!.querySelector<HTMLSelectElement>("#upload-type")?.value ?? "unclassified";
  const taskId = root!.querySelector<HTMLSelectElement>("#task-select")?.value ?? "";
  if (!sourceUrl || !displayName || (isClientPortal() && !taskId)) return;

  showLoading(true);
  try {
    const result = await registerDocumentReference(accessToken, activeOrganizationId, {
      sourceUrl,
      displayName,
      legalEntityId,
      documentType,
      ...(taskId ? { taskId } : {})
    });
    setMessage(
      `Referencia registrada: ${result.documentId}. El archivo sigue en ${providerLabel(result.sourceProvider)} y no fue copiado a NODALTRA.`,
      "success"
    );
    root!.querySelector<HTMLInputElement>("#source-url")!.value = "";
    root!.querySelector<HTMLInputElement>("#display-name")!.value = "";
    const taskSelect = root!.querySelector<HTMLSelectElement>("#task-select");
    if (taskSelect) taskSelect.value = "";
    const selected = root!.querySelector<HTMLDivElement>("#selected-file");
    if (selected) selected.hidden = true;
    showLoading(false);
    await Promise.all([loadDocuments(false), loadClientTasks()]);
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
    const pendingInvite = window.sessionStorage.getItem(pendingInviteKey);
    if (pendingInvite) {
      const accepted = await acceptClientInvitation(accessToken, pendingInvite);
      window.sessionStorage.removeItem(pendingInviteKey);
      invitationAcceptedNotice = `Acceso activado para ${accepted.organizationName}. Ya tienes una lista de documentos asignada.`;
    }
    const userLabel = user.profile.email ?? user.profile.name ?? user.profile.sub ?? "Usuario";
    renderAppShell(userLabel);
    await loadOrganizations();
    window.setInterval(() => {
      if (activeOrganizationId && document.visibilityState === "visible") {
        void loadInAppNotifications();
      }
    }, 60_000);
  } catch (error) {
    renderLogin(errorMessage(error));
  }
}

void boot();
