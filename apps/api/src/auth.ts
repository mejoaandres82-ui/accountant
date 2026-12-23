import { createRemoteJWKSet, jwtVerify } from "jose";
import type { AuthContext, Env } from "./types";
import { HttpError } from "./errors";

const jwksCache = new Map<string, ReturnType<typeof createRemoteJWKSet>>();
function getJwks(url: string): ReturnType<typeof createRemoteJWKSet> {
  const cached = jwksCache.get(url);
  if (cached) return cached;
  const jwks = createRemoteJWKSet(new URL(url), { cooldownDuration: 30_000, cacheMaxAge: 600_000, timeoutDuration: 5_000 });
  jwksCache.set(url, jwks);
  return jwks;
}

export async function authenticate(request: Request, env: Env): Promise<AuthContext> {
  const issuer = env.OIDC_ISSUER?.trim();
  const audience = env.OIDC_AUDIENCE?.trim();
  const jwksUrl = env.OIDC_JWKS_URL?.trim();
  if (!issuer || !audience || !jwksUrl) throw new HttpError(503, "AUTH_PROVIDER_NOT_CONFIGURED", "Authentication is not configured.");

  const header = request.headers.get("authorization");
  if (!header?.startsWith("Bearer ")) throw new HttpError(401, "AUTHENTICATION_REQUIRED", "A valid bearer token is required.");
  const token = header.slice(7).trim();
  if (!token || token.length > 16_384) throw new HttpError(401, "INVALID_TOKEN", "The access token is invalid.");

  try {
    const { payload } = await jwtVerify(token, getJwks(jwksUrl), { issuer, audience, algorithms: ["RS256", "ES256"] });
    if (typeof payload.sub !== "string" || payload.sub.length < 1 || payload.sub.length > 255) throw new Error("Invalid subject");
    return {
      subject: payload.sub,
      ...(typeof payload.email === "string" ? { email: payload.email } : {}),
      emailVerified: payload.email_verified === true,
      ...(typeof payload.name === "string" ? { displayName: payload.name } : {}),
      ...(typeof payload.jti === "string" ? { tokenId: payload.jti } : {})
    };
  } catch {
    throw new HttpError(401, "INVALID_TOKEN", "The access token is invalid or expired.");
  }
}
