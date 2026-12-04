import { createRemoteJWKSet, jwtVerify } from "jose";
import type { IncomingHttpHeaders } from "node:http";

export interface Authenticator {
  authenticate(headers: IncomingHttpHeaders): Promise<string>;
}

function bearerToken(headers: IncomingHttpHeaders): string {
  const header = headers.authorization;
  if (typeof header !== "string" || !header.startsWith("Bearer ")) {
    throw new AuthenticationError("A bearer token is required.");
  }
  const token = header.slice("Bearer ".length).trim();
  if (!token) throw new AuthenticationError("A bearer token is required.");
  return token;
}

function validatedSubject(subject: unknown): string {
  if (typeof subject !== "string" || subject.trim().length === 0 || subject.length > 255) {
    throw new AuthenticationError("The token has no valid subject.");
  }
  return subject;
}

export function createJwtAuthenticator(config: {
  jwksUrl: string;
  issuer: string;
  audience: string;
}): Authenticator {
  const jwksUrl = new URL(config.jwksUrl);
  const issuerUrl = new URL(config.issuer);
  if (jwksUrl.protocol !== "https:") throw new Error("AUTH_JWKS_URL must use HTTPS.");
  if (issuerUrl.protocol !== "https:") throw new Error("AUTH_ISSUER must use HTTPS.");
  if (!config.audience.trim()) throw new Error("AUTH_AUDIENCE must not be empty.");
  const jwks = createRemoteJWKSet(jwksUrl);

  return {
    async authenticate(headers) {
      try {
        const { payload } = await jwtVerify(bearerToken(headers), jwks, {
          issuer: config.issuer,
          audience: config.audience,
          algorithms: ["RS256", "ES256"],
          requiredClaims: ["exp", "iat", "sub"],
          maxTokenAge: "1h",
        });
        return validatedSubject(payload.sub);
      } catch {
        throw new AuthenticationError("The session token is invalid or expired.");
      }
    },
  };
}

/**
 * Verifies first-party session JWTs signed by this API. The signing key must
 * be a random secret of at least 32 bytes, stored only in the server secret
 * manager. This verifier deliberately accepts HS256 only and never falls back
 * to the external JWKS verifier.
 */
export function createLocalJwtAuthenticator(config: {
  secret: string;
  issuer: string;
  audience: string;
}): Authenticator {
  const secret = new TextEncoder().encode(config.secret);
  if (secret.byteLength < 32) {
    throw new Error("LOCAL_AUTH_SECRET must contain at least 32 bytes.");
  }
  if (!config.issuer.startsWith("https://")) {
    throw new Error("LOCAL_AUTH_ISSUER must use HTTPS.");
  }
  if (!config.audience.trim()) {
    throw new Error("LOCAL_AUTH_AUDIENCE must not be empty.");
  }

  return {
    async authenticate(headers) {
      try {
        const { payload } = await jwtVerify(bearerToken(headers), secret, {
          issuer: config.issuer,
          audience: config.audience,
          algorithms: ["HS256"],
          requiredClaims: ["exp", "iat", "sub"],
          maxTokenAge: "15m",
        });
        return validatedSubject(payload.sub);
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
