import { handleAsNodeRequest } from "cloudflare:node";

import { createJwtAuthenticator } from "../src/auth.js";
import { createApiServer } from "../src/server.js";
import {
  createHyperdriveUserDatabase,
  probeHyperdrive,
} from "./hyperdrive-database.js";

interface HyperdriveBinding {
  connectionString: string;
}

interface Env {
  HYPERDRIVE: HyperdriveBinding;
  AUTH_JWKS_URL: string;
  AUTH_ISSUER: string;
  AUTH_AUDIENCE: string;
  ADMIN_ACTIVATION_PEPPER: string;
}

const SERVER_PORT = 8787;
let initialization: Promise<void> | undefined;

/**
 * Optional Cloudflare Worker entry point.
 *
 * The existing Node/Docker entry point remains unchanged. Cloudflare bindings
 * are read only at request time, and no provider secrets are embedded here.
 */
function initializeServer(env: Env): Promise<void> {
  if (!initialization) {
    initialization = Promise.resolve().then(() => {
      const required = [
        env.HYPERDRIVE?.connectionString,
        env.AUTH_JWKS_URL,
        env.AUTH_ISSUER,
        env.AUTH_AUDIENCE,
        env.ADMIN_ACTIVATION_PEPPER,
      ];
      if (required.some((value) => typeof value !== "string" || !value.trim())) {
        throw new Error("Required Cloudflare Worker bindings are missing.");
      }

      const database = createHyperdriveUserDatabase(
        env.HYPERDRIVE.connectionString,
      );
      const server = createApiServer({
        authenticator: createJwtAuthenticator({
          jwksUrl: env.AUTH_JWKS_URL,
          issuer: env.AUTH_ISSUER,
          audience: env.AUTH_AUDIENCE,
        }),
        database,
        adminActivationPepper: env.ADMIN_ACTIVATION_PEPPER,
        readiness: () => probeHyperdrive(env.HYPERDRIVE.connectionString),
      });

      // In Workers, the port is an internal routing key for
      // handleAsNodeRequest, not an externally bound TCP listener.
      server.listen(SERVER_PORT);
    });
  }
  return initialization;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      await initializeServer(env);
      return await handleAsNodeRequest(SERVER_PORT, request);
    } catch {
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
