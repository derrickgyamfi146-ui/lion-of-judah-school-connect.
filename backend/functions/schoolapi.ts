import { Pool } from "pg";

import { createJwtAuthenticator } from "../src/auth.js";
import { createApiFetchHandler } from "../src/fetch-server.js";
import { createUserDatabase } from "../src/database.js";
import { isSchoolDatabaseReady } from "../src/database-readiness.js";

function required(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
}

let handler: ((request: Request) => Promise<Response>) | undefined;
let pool: Pool | undefined;

function getHandler(): (request: Request) => Promise<Response> {
  if (handler) return handler;

  const databaseUrl = required("DATABASE_URL");
  const jwksUrl = required("AUTH_JWKS_URL");
  const issuer = required("AUTH_ISSUER");
  const audience = required("AUTH_AUDIENCE");

  // Neon injects the branch's pooled DATABASE_URL at function runtime.
  // Keep the pool small because function instances can scale independently.
  pool = new Pool({
    connectionString: databaseUrl,
    max: 3,
    connectionTimeoutMillis: 10_000,
    idleTimeoutMillis: 10_000,
    ssl: { rejectUnauthorized: true },
  });
  pool.on("error", () => {
    // Do not log connection details or credentials from a pooled connection.
  });

  handler = createApiFetchHandler({
    authenticator: createJwtAuthenticator({
      jwksUrl,
      issuer,
      audience,
    }),
    database: createUserDatabase(pool),
    readiness: () => isSchoolDatabaseReady(pool!),
    rateLimitMaxRequests: 600,
    rateLimitWindowMs: 60_000,
    guardianLinkRequestRateLimitMaxRequests: 10,
    guardianLinkRequestRateLimitWindowMs: 60_000,
  });
  return handler;
}

export default {
  async fetch(request: Request): Promise<Response> {
    try {
      return await getHandler()(request);
    } catch {
      // Startup failures must not leak env values, connection strings or JWT configuration.
      return Response.json(
        {
          code: "SERVICE_STARTUP_FAILED",
          message: "The school service is not ready. Please try again later.",
        },
        {
          status: 503,
          headers: {
            "cache-control": "no-store",
            "x-content-type-options": "nosniff",
          },
        },
      );
    }
  },
};
