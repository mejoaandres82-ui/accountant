function clean(value: string | undefined): string {
  return (value ?? "").trim().replace(/\/+$/, "");
}

export const config = {
  apiBaseUrl: clean(import.meta.env.VITE_API_BASE_URL),
  oidcAuthority: clean(import.meta.env.VITE_OIDC_AUTHORITY),
  oidcClientId: (import.meta.env.VITE_OIDC_CLIENT_ID ?? "").trim(),
  oidcScope: (import.meta.env.VITE_OIDC_SCOPE ?? "openid profile email").trim(),
  oidcAudience: (import.meta.env.VITE_OIDC_AUDIENCE ?? "").trim(),
  oidcResource: (import.meta.env.VITE_OIDC_RESOURCE ?? "").trim(),
  redirectUri: (import.meta.env.VITE_OIDC_REDIRECT_URI ?? "").trim() || `${window.location.origin}/auth/callback`,
  postLogoutRedirectUri: (import.meta.env.VITE_OIDC_POST_LOGOUT_REDIRECT_URI ?? "").trim() || window.location.origin
};

export const authConfigured = Boolean(config.oidcAuthority && config.oidcClientId);
export const apiConfigured = Boolean(config.apiBaseUrl);

export function missingConfiguration(): string[] {
  const missing: string[] = [];
  if (!config.apiBaseUrl) missing.push("VITE_API_BASE_URL");
  if (!config.oidcAuthority) missing.push("VITE_OIDC_AUTHORITY");
  if (!config.oidcClientId) missing.push("VITE_OIDC_CLIENT_ID");
  return missing;
}
