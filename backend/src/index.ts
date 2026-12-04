import { Pool } from "pg";
import { createJwtAuthenticator } from "./auth.js";
import { createUserDatabase } from "./database.js";
import { isSchoolDatabaseReady } from "./database-readiness.js";
import { createApiServer } from "./server.js";

function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
}

const pool = new Pool({
  connectionString: required("DATABASE_URL"),
  max: Number(process.env.DB_POOL_SIZE ?? "5"),
  ssl: process.env.DB_SSL === "false" ? false : { rejectUnauthorized: true },
});

const authenticator = createJwtAuthenticator({
  jwksUrl: required("AUTH_JWKS_URL"),
  issuer: required("AUTH_ISSUER"),
  audience: required("AUTH_AUDIENCE"),
});

const server = createApiServer({
  authenticator,
  database: createUserDatabase(pool),
  adminActivationPepper: required("ADMIN_ACTIVATION_PEPPER"),
  readiness: () => isSchoolDatabaseReady(pool),
});

const port = Number(process.env.PORT ?? "8080");
server.listen(port, "0.0.0.0", () => {
  process.stdout.write(`School Connect API listening on port ${port}\n`);
});

async function shutdown(): Promise<void> {
  server.close();
  await pool.end();
}
process.on("SIGTERM", () => void shutdown());
process.on("SIGINT", () => void shutdown());
