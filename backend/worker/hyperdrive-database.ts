import { Client } from "pg";

import { UnknownAccountError, type Queryable, type UserDatabase } from "../src/database.js";
import { isSchoolDatabaseReady } from "../src/database-readiness.js";

interface HyperdrivePgResult {
  rows: Record<string, unknown>[];
}

interface HyperdrivePgClient {
  connect(): Promise<void>;
  query(text: string, values?: unknown[]): Promise<HyperdrivePgResult>;
  end(): Promise<void>;
}

export type HyperdrivePgClientFactory = (
  connectionString: string,
) => HyperdrivePgClient;

const defaultClientFactory: HyperdrivePgClientFactory = (connectionString) =>
  new Client({ connectionString }) as unknown as HyperdrivePgClient;

/**
 * Opens one pg.Client per Worker request. Hyperdrive owns the underlying
 * connection pool, so this avoids keeping a process-local pg.Pool alive in a
 * Worker isolate. The transaction and role context match createUserDatabase.
 */
export function createHyperdriveUserDatabase(
  connectionString: string,
  createClient: HyperdrivePgClientFactory = defaultClientFactory,
): UserDatabase {
  if (!connectionString.trim()) {
    throw new Error("The Hyperdrive connection string is required.");
  }

  return {
    async withUser<T>(
      identitySubject: string,
      work: (db: Queryable, userId: string) => Promise<T>,
    ): Promise<T> {
      const client = createClient(connectionString);
      let transactionStarted = false;
      try {
        await client.connect();
        await client.query("BEGIN");
        transactionStarted = true;
        await client.query("SET LOCAL ROLE school_app_api");
        const identity = await client.query(
          "SELECT public.resolve_identity_subject($1) AS user_id",
          [identitySubject],
        );
        const userId = identity.rows[0]?.user_id;
        if (typeof userId !== "string") {
          throw new UnknownAccountError();
        }
        await client.query("SELECT set_config('app.user_id', $1, true)", [
          userId,
        ]);

        const db: Queryable = {
          query: (sql, values) => client.query(sql, values),
        };
        const result = await work(db, userId);
        await client.query("COMMIT");
        transactionStarted = false;
        return result;
      } catch (error) {
        if (transactionStarted) {
          try {
            await client.query("ROLLBACK");
          } catch {
            // Preserve the original request/database error.
          }
        }
        throw error;
      } finally {
        try {
          await client.end();
        } catch {
          // A close error must not replace the request's outcome.
        }
      }
    },
    async withIdentity<T>(work: (db: Queryable) => Promise<T>): Promise<T> {
      const client = createClient(connectionString);
      let transactionStarted = false;
      try {
        await client.connect();
        await client.query("BEGIN");
        transactionStarted = true;
        await client.query("SET LOCAL ROLE school_app_api");
        const db: Queryable = {
          query: (sql, values) => client.query(sql, values),
        };
        const result = await work(db);
        await client.query("COMMIT");
        transactionStarted = false;
        return result;
      } catch (error) {
        if (transactionStarted) {
          try {
            await client.query("ROLLBACK");
          } catch {
            // Preserve the original request/database error.
          }
        }
        throw error;
      } finally {
        try {
          await client.end();
        } catch {
          // A close error must not replace the request's outcome.
        }
      }
    },
  };
}

/** A fail-closed readiness probe using a fresh Hyperdrive-backed client. */
export async function probeHyperdrive(
  connectionString: string,
  createClient: HyperdrivePgClientFactory = defaultClientFactory,
): Promise<boolean> {
  const client = createClient(connectionString);
  try {
    await client.connect();
    return await isSchoolDatabaseReady(client);
  } catch {
    return false;
  } finally {
    try {
      await client.end();
    } catch {
      // Readiness is already false or the query completed successfully.
    }
  }
}
