import type { Pool, PoolClient } from "pg";

export interface Queryable {
  query(
    text: string,
    values?: unknown[],
  ): Promise<{ rows: Record<string, unknown>[] }>;
}

export interface UserDatabase {
  withUser<T>(
    identitySubject: string,
    work: (db: Queryable, userId: string) => Promise<T>,
  ): Promise<T>;
  /** Runs a narrowly scoped, SECURITY DEFINER operation before a new identity is mapped. */
  withIdentity<T>(work: (db: Queryable) => Promise<T>): Promise<T>;
}

export function createUserDatabase(pool: Pool): UserDatabase {
  return {
    async withUser<T>(
      identitySubject: string,
      work: (db: Queryable, userId: string) => Promise<T>,
    ): Promise<T> {
      const client: PoolClient = await pool.connect();
      try {
        await client.query("BEGIN");
        await client.query("SET LOCAL ROLE school_app_api");
        const identity = await client.query(
          "SELECT public.resolve_identity_subject($1) AS user_id",
          [identitySubject],
        );
        const userId = identity.rows[0]?.user_id;
        if (typeof userId !== "string") {
          throw new UnknownAccountError();
        }
        await client.query("SELECT set_config('app.user_id', $1, true)", [userId]);
        const result = await work(client, userId);
        await client.query("COMMIT");
        return result;
      } catch (error) {
        await client.query("ROLLBACK");
        throw error;
      } finally {
        client.release();
      }
    },
    async withIdentity<T>(work: (db: Queryable) => Promise<T>): Promise<T> {
      const client: PoolClient = await pool.connect();
      try {
        await client.query("BEGIN");
        await client.query("SET LOCAL ROLE school_app_api");
        const result = await work(client);
        await client.query("COMMIT");
        return result;
      } catch (error) {
        await client.query("ROLLBACK");
        throw error;
      } finally {
        client.release();
      }
    },
  };
}

export class UnknownAccountError extends Error {
  constructor() {
    super("This identity is not registered for the school application.");
    this.name = "UnknownAccountError";
  }
}
