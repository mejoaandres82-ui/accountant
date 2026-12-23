import { UserManager, WebStorageStateStore, type User } from "oidc-client-ts";
import { authConfigured, config } from "./config";

let manager: UserManager | undefined;

function getManager(): UserManager {
  if (!authConfigured) throw new Error("El proveedor de identidad aún no está configurado.");
  if (!manager) {
    const extraQueryParams: Record<string, string> = {};
    if (config.oidcAudience) extraQueryParams.audience = config.oidcAudience;
    if (config.oidcResource) extraQueryParams.resource = config.oidcResource;

    manager = new UserManager({
      authority: config.oidcAuthority,
      client_id: config.oidcClientId,
      redirect_uri: config.redirectUri,
      post_logout_redirect_uri: config.postLogoutRedirectUri,
      response_type: "code",
      scope: config.oidcScope,
      extraQueryParams,
      userStore: new WebStorageStateStore({ store: window.sessionStorage }),
      monitorSession: false,
      automaticSilentRenew: false,
      loadUserInfo: true
    });
  }
  return manager;
}

export async function completeLoginRedirect(): Promise<void> {
  if (!authConfigured) return;
  if (window.location.pathname === "/auth/callback") {
    await getManager().signinRedirectCallback();
    window.history.replaceState({}, document.title, "/");
  }
}

export async function currentUser(): Promise<User | null> {
  if (!authConfigured) return null;
  const user = await getManager().getUser();
  return user && !user.expired ? user : null;
}

export async function signIn(): Promise<void> {
  await getManager().signinRedirect();
}

export async function signOut(): Promise<void> {
  if (!authConfigured) return;
  await getManager().signoutRedirect();
}
