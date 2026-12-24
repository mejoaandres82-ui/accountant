import { config } from "./config";

type LocalBankAccount = {
  id: string;
  bank_name: string;
  account_reference_masked: string;
  currency_code: string;
  verification_status: string;
  mapping_id: string | null;
  ledger_account_id: string | null;
};
type LocalAccountsResponse = {
  bankAccounts?: LocalBankAccount[];
  error?: { message?: string };
};
type SyncfySessionResponse = {
  sessionToken: string;
  mode: "sandbox" | "production";
  error?: { message?: string };
};
type SyncfyProviderAccount = {
  provider_credential_ref: string;
  provider_account_ref: string;
  bank_name: string | null;
  account_name: string;
  account_reference_masked: string | null;
  currency_code: string | null;
  available_balance: string | null;
  mapping_status: "pending_mapping" | "mapped" | "disabled";
  mapped_bank_account_id: string | null;
  credential_status: string;
  site_name: string | null;
};
type SyncfyAccountsResponse = {
  accounts?: SyncfyProviderAccount[];
  error?: { message?: string };
};
type SyncfyDiscoverResponse = {
  credentialId: string;
  credentialStatus: string;
  requiresReauthentication: boolean;
  accounts: Array<{
    providerAccountId: string;
    bankName: string;
    accountName: string;
    accountReferenceMasked: string | null;
    currencyCode: string | null;
    availableBalance: string | null;
  }>;
  error?: { message?: string };
};
type SyncfyWidgetCredential = { id_credential?: string };
type SyncfyWidgetError = { message?: string; longMessage?: string };
type SyncfyWidgetInstance = {
  open(): void;
  close(): void;
  on(eventName: string, callback: (...args: any[]) => void): void;
  setToken?(token: string): void;
};
type SyncfyWidgetConstructor = new (params: Record<string, unknown>) => SyncfyWidgetInstance;

declare global {
  interface Window {
    SyncfyWidget?: SyncfyWidgetConstructor;
  }
}

function create<K extends keyof HTMLElementTagNameMap>(
  tag: K, className?: string, text?: string
): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function apiBase(organizationId: string): string {
  return config.apiBaseUrl + "/api/v1/orgs/" + encodeURIComponent(organizationId);
}

async function request<T>(
  base: string, token: string, path: string, method = "GET", body?: unknown
): Promise<T> {
  const response = await fetch(base + path, {
    method,
    headers: {
      Authorization: "Bearer " + token,
      Accept: "application/json",
      "Content-Type": "application/json"
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    credentials: "omit",
    cache: "no-store"
  });
  let result: any;
  try { result = await response.json(); }
  catch { throw new Error("La API de Accountant no devolvió una respuesta válida."); }
  if (!response.ok) {
    throw new Error(result?.error?.message ?? "No fue posible completar la operación.");
  }
  return result as T;
}

let widgetAssetsPromise: Promise<void> | null = null;

function loadSyncfyWidgetAssets(): Promise<void> {
  const globalWindow = window as Window & { global?: Window };
  if (!globalWindow.global) globalWindow.global = window;
  if (window.SyncfyWidget) return Promise.resolve();
  if (widgetAssetsPromise) return widgetAssetsPromise;
  widgetAssetsPromise = new Promise<void>((resolve, reject) => {
    const existingCss = document.querySelector<HTMLLinkElement>('link[data-syncfy-widget-css]');
    if (!existingCss) {
      const css = document.createElement("link");
      css.rel = "stylesheet";
      css.href = "https://syncfy.com/widget/v3/syncfy-authentication-widget.css";
      css.dataset.syncfyWidgetCss = "true";
      document.head.append(css);
    }

    const existingScript = document.querySelector<HTMLScriptElement>('script[data-syncfy-widget-js]');
    if (existingScript) {
      if (window.SyncfyWidget) { resolve(); return; }
      existingScript.addEventListener("load", () => resolve(), { once: true });
      existingScript.addEventListener("error", () => reject(new Error("No fue posible cargar el widget seguro de Syncfy.")), { once: true });
      return;
    }
    const script = document.createElement("script");
    script.src = "https://syncfy.com/widget/v3/syncfy-authentication-widget.js";
    script.async = true;
    script.dataset.syncfyWidgetJs = "true";
    script.onload = () => resolve();
    script.onerror = () => reject(new Error("No fue posible cargar el widget seguro de Syncfy."));
    document.head.append(script);
  }).catch(error => {
    widgetAssetsPromise = null;
    throw error;
  });
  return widgetAssetsPromise;
}

export function createSyncfyBankFeedPanel(
  token: string,
  organizationId: string,
  legalEntityId: string
): HTMLElement {
  const base = apiBase(organizationId);
  const panel = create("section");
  panel.style.cssText = "padding:16px;border:1px solid #cbd5e1;border-radius:12px;margin:14px 0;background:#f8fafc";
  const heading = create("h3", undefined, "Conexiones bancarias automáticas · Syncfy");
  heading.style.marginTop = "0";
  const description = create("p", undefined,
    "Conecta una institución una sola vez. El titular autoriza dentro de Syncfy; Accountant recibe movimientos y los concilia sin volver a pedir archivos CSV. Las contraseñas y códigos MFA no pasan por NODALTRA.");
  description.style.cssText = "font-size:13px;line-height:1.5;color:#475569";
  const connectButton = create("button", "button button--primary", "Conectar banco o institución");
  const refreshButton = create("button", "button button--secondary", "Actualizar conexiones");
  refreshButton.style.marginLeft = "8px";
  const status = create("p");
  status.setAttribute("role", "status");
  status.setAttribute("aria-live", "polite");
  status.style.cssText = "white-space:pre-wrap;font-size:13px;color:#334155";
  const widgetMount = create("div");
  widgetMount.id = "syncfy-widget-" + crypto.randomUUID().replace(/-/g, "");
  widgetMount.style.cssText = "min-height:0";
  const listHeading = create("strong", undefined, "Cuentas detectadas y vinculadas");
  const accountList = create("div");
  accountList.style.cssText = "display:grid;gap:10px;margin-top:10px";
  const helper = create("p", undefined,
    "Requisito: la cuenta local debe estar registrada, verificada por una segunda persona y tener moneda compatible. La vinculación al mayor contable se configura en el panel de conciliación.");
  helper.style.cssText = "font-size:12px;color:#64748b";

  let widget: SyncfyWidgetInstance | null = null;

  async function getLocalBankAccounts(): Promise<LocalBankAccount[]> {
    const data = await request<LocalAccountsResponse>(
      base, token, "/treasury/bank-accounts?legalEntityId=" + encodeURIComponent(legalEntityId)
    );
    return data.bankAccounts ?? [];
  }

  async function refreshConnections(): Promise<void> {
    refreshButton.disabled = true;
    try {
      const [local, remote] = await Promise.all([
        getLocalBankAccounts(),
        request<SyncfyAccountsResponse>(
          base, token, "/treasury/syncfy/accounts?legalEntityId=" + encodeURIComponent(legalEntityId)
        )
      ]);
      renderAccounts(remote.accounts ?? [], local);
      status.textContent = "Conexiones actualizadas.";
    } finally {
      refreshButton.disabled = false;
    }
  }

  function renderAccounts(remote: SyncfyProviderAccount[], local: LocalBankAccount[]): void {
    accountList.replaceChildren();
    if (!remote.length) {
      accountList.append(create("p", undefined, "Todavía no hay cuentas conectadas. Usa «Conectar banco o institución» para iniciar la autorización."));
      return;
    }
    for (const account of remote) {
      const card = create("article");
      card.style.cssText = "border:1px solid #dbe3ee;border-radius:9px;padding:12px;background:#fff";
      const title = create("strong", undefined,
        (account.bank_name ?? account.site_name ?? "Institución bancaria") + " · " + account.account_name);
      const metadata = create("p");
      metadata.style.cssText = "font-size:12px;color:#64748b;margin:5px 0 9px";
      metadata.textContent = [
        account.account_reference_masked ?? "referencia no expuesta",
        account.currency_code ?? "moneda pendiente de confirmar",
        account.available_balance ? "saldo reportado: " + account.available_balance : "",
        "credencial: " + account.credential_status
      ].filter(Boolean).join(" · ");
      card.append(title, metadata);

      if (account.credential_status === "disabled") {
        const disabled = create("p", undefined, "Credencial revocada en Syncfy. La sincronización automática está detenida; los movimientos ya importados se conservaron.");
        disabled.style.cssText = "margin:0;color:#92400e;font-size:13px";
        const reconnect = create("button", "button button--secondary", "Conectar de nuevo");
        reconnect.style.marginTop = "8px";
        reconnect.onclick = () => { void startWidget(); };
        card.append(disabled,reconnect);
      } else if (account.mapping_status === "mapped" && account.mapped_bank_account_id) {
        const localAccount = local.find(item => item.id === account.mapped_bank_account_id);
        const mapped = create("p", undefined,
          "Vinculada a " + (localAccount
            ? localAccount.bank_name + " · " + localAccount.account_reference_masked
            : "la cuenta bancaria local") + ". Sincronización automática habilitada.");
        mapped.style.cssText = "margin:0;color:#166534;font-size:13px";
        const disconnect = create("button", "button button--secondary", "Desconectar Syncfy");
        disconnect.style.marginTop = "8px";
        disconnect.onclick = async () => {
          if (!window.confirm("¿Revocar la autorización de Syncfy para esta institución? Se detendrá la sincronización; los movimientos históricos y asientos se conservarán.")) return;
          disconnect.disabled = true;
          status.textContent = "Revocando autorización en Syncfy...";
          try {
            await request(
              base,token,
              "/treasury/syncfy/credentials/"+encodeURIComponent(account.provider_credential_ref)+"/revoke",
              "POST",
              {legalEntityId}
            );
            status.textContent = "Autorización revocada en Syncfy y sincronización detenida.";
            await refreshConnections();
          } catch (error) {
            status.textContent = error instanceof Error ? error.message : "No fue posible revocar la autorización.";
          } finally {
            disconnect.disabled = false;
          }
        };
        card.append(mapped,disconnect);
      } else if (account.mapping_status !== "disabled") {
        const localSelect = create("select");
        localSelect.style.cssText = "display:block;width:100%;padding:9px;margin:6px 0";
        const blank = create("option");
        blank.value = "";
        blank.textContent = "Selecciona una cuenta local verificada";
        localSelect.append(blank);
        const eligible = local.filter(item =>
          item.verification_status === "verified" &&
          (!account.currency_code || item.currency_code === account.currency_code)
        );
        for (const item of eligible) {
          const option = create("option");
          option.value = item.id;
          option.textContent = item.bank_name + " · " + item.account_reference_masked + " · " + item.currency_code;
          localSelect.append(option);
        }
        const link = create("button", "button button--secondary", "Vincular cuenta");
        link.disabled = eligible.length === 0;
        link.onclick = async () => {
          const localAccount = eligible.find(item => item.id === localSelect.value);
          if (!localAccount) { status.textContent = "Selecciona una cuenta local verificada."; return; }
          link.disabled = true;
          status.textContent = "Validando y vinculando la cuenta...";
          try {
            await request(base, token, "/treasury/syncfy/accounts/map", "POST", {
              legalEntityId,
              credentialId: account.provider_credential_ref,
              providerAccountId: account.provider_account_ref,
              bankAccountId: localAccount.id,
              currencyCode: localAccount.currency_code
            });
            status.textContent = "Cuenta vinculada. La sincronización automática comenzará al recibir la primera actualización de Syncfy.";
            await refreshConnections();
          } catch (error) {
            status.textContent = error instanceof Error ? error.message : "No fue posible vincular la cuenta.";
          } finally {
            link.disabled = false;
          }
        };
        if (!eligible.length) {
          const missing = create("p", undefined,
            "No hay una cuenta local verificada con la moneda compatible. Registra o verifica la cuenta local antes de vincular.");
          missing.style.cssText = "font-size:12px;color:#92400e";
          card.append(missing);
        }
        card.append(localSelect, link);
      }
      if (account.credential_status === "reauthentication_required") {
        const reauth = create("button", "button button--secondary", "Volver a autenticar");
        reauth.style.marginTop = "8px";
        reauth.onclick = () => { void startWidget(account.provider_credential_ref); };
        card.append(reauth);
      }
      accountList.append(card);
    }
  }

  async function startWidget(credentialId?: string): Promise<void> {
    connectButton.disabled = true;
    status.textContent = "Preparando conexión segura con Syncfy...";
    try {
      const session = await request<SyncfySessionResponse>(
        base, token, "/treasury/syncfy/session", "POST", { legalEntityId }
      );
      await loadSyncfyWidgetAssets();
      if (!window.SyncfyWidget) throw new Error("El widget de Syncfy no está disponible.");

      widgetMount.replaceChildren();
      widgetMount.style.minHeight = "120px";
      const params: Record<string, unknown> = {
        token: session.sessionToken,
        element: widgetMount,
        enableTestMode: session.mode === "sandbox",
        refreshTokenFunction: async () => {
          const renewed = await request<SyncfySessionResponse>(
            base, token, "/treasury/syncfy/session", "POST", { legalEntityId }
          );
          return { token: renewed.sessionToken };
        },
        config: {
          locale: "es",
          client: { name: "NODALTRA Accountant OS" },
          entrypoint: credentialId
            ? { country: "MX", credential: credentialId }
            : { country: "MX" },
          navigation: {
            displayBusinessSites: true,
            displayPersonalSites: true,
            displayPrivacyScreen: true,
            displayStatusInToast: true,
            displayLongDescription: true,
            disableFormAutocomplete: true
          }
        }
      };
      widget = new window.SyncfyWidget(params);
      widget.on("status", () => {
        status.textContent = "Syncfy está conectando y sincronizando la institución. Mantén esta ventana abierta hasta finalizar.";
      });
      widget.on("success", async (credential: SyncfyWidgetCredential) => {
        const id = credential?.id_credential;
        if (!id) {
          status.textContent = "Syncfy finalizó, pero no devolvió el identificador de la conexión. Actualiza la pantalla y revisa el estado.";
          return;
        }
        status.textContent = "Conexión autorizada. Descubriendo cuentas...";
        try {
          const discovered = await request<SyncfyDiscoverResponse>(
            base, token,
            "/treasury/syncfy/credentials/" + encodeURIComponent(id) + "/discover",
            "POST",
            { legalEntityId }
          );
          status.textContent = discovered.requiresReauthentication
            ? "La institución requiere una nueva autenticación. Vuelve a intentarlo."
            : "Se detectaron " + discovered.accounts.length + " cuentas. Vincula cada cuenta con su cuenta local verificada.";
          await refreshConnections();
          const known = new Set((discovered.accounts ?? []).map(item => item.providerAccountId));
          if (known.size) {
            const fresh = await request<SyncfyAccountsResponse>(
              base, token, "/treasury/syncfy/accounts?legalEntityId=" + encodeURIComponent(legalEntityId)
            );
            renderAccounts(fresh.accounts ?? [], await getLocalBankAccounts());
          }
        } catch (error) {
          status.textContent = error instanceof Error ? error.message : "La conexión se autorizó, pero no fue posible descubrir las cuentas.";
        }
      });
      widget.on("error", (_credential: unknown, jobError: SyncfyWidgetError) => {
        status.textContent = jobError?.message ?? "Syncfy no pudo completar la conexión. Revisa el mensaje del widget y vuelve a intentarlo.";
      });
      widget.on("api-error", () => {
        status.textContent = "Syncfy reportó un error de conexión. Vuelve a intentarlo o revisa la autenticación.";
      });
      widget.on("closed", () => {
        widgetMount.style.minHeight = "0";
      });
      widget.open();
      status.textContent = session.mode === "sandbox"
        ? "Modo sandbox de Syncfy. Utiliza datos de prueba."
        : "Modo producción de Syncfy. El titular debe autorizar la institución.";
    } catch (error) {
      status.textContent = error instanceof Error ? error.message : "No fue posible iniciar la conexión con Syncfy.";
    } finally {
      connectButton.disabled = false;
    }
  }

  connectButton.onclick = () => { void startWidget(); };
  refreshButton.onclick = () => {
    void refreshConnections().catch(error => {
      status.textContent = error instanceof Error ? error.message : "No fue posible actualizar las conexiones.";
    });
  };
  panel.append(heading, description, connectButton, refreshButton, status, widgetMount, listHeading, accountList, helper);
  void refreshConnections().catch(error => {
    status.textContent = error instanceof Error ? error.message : "No fue posible cargar las conexiones de Syncfy.";
  });
  return panel;
}
