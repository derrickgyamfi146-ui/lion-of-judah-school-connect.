import { createRemoteJWKSet, jwtVerify } from "jose";
import type { IncomingHttpHeaders } from "node:http";

export interface Authenticator {
  authenticate(headers: IncomingHttpHeaders): Promise<string>;
}

export function createJwtAuthenticator(config: {
  jwksUrl: string;
  issuer: string;
  audience: string;
}): Authenticator {
  const jwksUrl = new URL(config.jwksUrl);
  const issuerUrl = new URL(config.issuer);
  if (jwksUrl.protocol !== "https:") {
    throw new Error("AUTH_JWKS_URL must use HTTPS.");
  }
  if (issuerUrl.protocol !== "https:") {
    throw new Error("AUTH_ISSUER must use HTTPS.");
  }
  if (!config.audience.trim()) {
    throw new Error("AUTH_AUDIENCE must not be empty.");
  }
  const jwks = createRemoteJWKSet(jwksUrl);

  return {
    async authenticate(headers) {
      const header = headers.authorization;
      if (typeof header !== "string" || !header.startsWith("Bearer ")) {
        throw new AuthenticationError("A bearer token is required.");
      }
      const token = header.slice("Bearer ".length).trim();
      if (!token) throw new AuthenticationError("A bearer token is required.");

      try {
        const { payload } = await jwtVerify(token, jwks, {
          issuer: config.issuer,
          audience: config.audience,
          algorithms: ["RS256", "ES256"],
          requiredClaims: ["exp", "iat", "sub"],
          maxTokenAge: "15m",
        });
        if (typeof payload.sub !== "string" ||
            payload.sub.trim().length === 0 ||
            payload.sub.length > 255) {
          throw new AuthenticationError("The token has no valid subject.");
        }
        return payload.sub;
      } catch {
        throw new AuthenticationError("The session token is invalid or expired.");
      }
    },
  };
}

export class AuthenticationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AuthenticationError";
  }
}
