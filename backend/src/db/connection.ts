import { PGlite, type Transaction } from '@electric-sql/pglite';
import fs from 'node:fs';
import path from 'node:path';
import pg from 'pg';
import { env } from '../config/env.js';

const { Pool, types } = pg;

// Return PostgreSQL int8 (COUNT, integer SUM) and numeric (ROUND) as JS numbers
types.setTypeParser(20, (val: string) => Number.parseInt(val, 10));
types.setTypeParser(1700, (val: string) => Number.parseFloat(val));

export interface DbRunResult {
  rowCount: number;
}

export interface DbClient {
  query<T extends object = Record<string, unknown>>(sql: string, params?: unknown[]): Promise<T[]>;
  queryOne<T extends object = Record<string, unknown>>(
    sql: string,
    params?: unknown[],
  ): Promise<T | undefined>;
  run(sql: string, params?: unknown[]): Promise<DbRunResult>;
  exec(sql: string): Promise<void>;
}

interface RawPgBackend {
  kind: 'pg' | 'pglite';
  pool?: pg.Pool;
  pglite?: PGlite;
  client: DbClient;
  withTransaction<T>(fn: (tx: DbClient) => Promise<T>): Promise<T>;
  close(): Promise<void>;
}

let activeBackend: RawPgBackend | null = null;
let initPromise: Promise<RawPgBackend> | null = null;

/**
 * Converts `?` positional placeholders (outside single-quoted SQL literals)
 * into PostgreSQL `$1, $2, ...` placeholders.
 */
export function toPgPlaceholders(sql: string): string {
  if (!sql.includes('?')) return sql;
  let out = '';
  let idx = 1;
  let inSingleQuote = false;
  for (let i = 0; i < sql.length; i++) {
    const ch = sql[i];
    if (ch === "'") {
      out += ch;
      if (inSingleQuote && sql[i + 1] === "'") {
        out += "'";
        i += 1;
      } else {
        inSingleQuote = !inSingleQuote;
      }
      continue;
    }
    if (ch === '?' && !inSingleQuote) {
      out += `$${idx++}`;
      continue;
    }
    out += ch;
  }
  return out;
}

function normalizeRow<T extends object>(row: Record<string, unknown>): T {
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(row)) {
    if (typeof value === 'bigint') {
      out[key] = Number(value);
    } else {
      out[key] = value;
    }
  }
  return out as T;
}

function wrapPgQueryable(q: pg.Pool | pg.PoolClient): DbClient {
  return {
    async query<T extends object = Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<T[]> {
      const res = await q.query(toPgPlaceholders(sql), params);
      return res.rows.map((r) => normalizeRow<T>(r as Record<string, unknown>));
    },
    async queryOne<T extends object = Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<T | undefined> {
      const res = await q.query(toPgPlaceholders(sql), params);
      if (res.rows.length === 0) return undefined;
      return normalizeRow<T>(res.rows[0] as Record<string, unknown>);
    },
    async run(sql: string, params: unknown[] = []): Promise<DbRunResult> {
      const res = await q.query(toPgPlaceholders(sql), params);
      return { rowCount: res.rowCount ?? 0 };
    },
    async exec(sql: string): Promise<void> {
      await q.query(sql);
    },
  };
}

function wrapPgliteQueryable(q: PGlite | Transaction): DbClient {
  return {
    async query<T extends object = Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<T[]> {
      const res = await q.query<Record<string, unknown>>(toPgPlaceholders(sql), params);
      return res.rows.map((r) => normalizeRow<T>(r));
    },
    async queryOne<T extends object = Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<T | undefined> {
      const res = await q.query<Record<string, unknown>>(toPgPlaceholders(sql), params);
      if (res.rows.length === 0) return undefined;
      return normalizeRow<T>(res.rows[0]);
    },
    async run(sql: string, params: unknown[] = []): Promise<DbRunResult> {
      const res = await q.query(toPgPlaceholders(sql), params);
      return { rowCount: res.affectedRows ?? res.rows.length ?? 0 };
    },
    async exec(sql: string): Promise<void> {
      await q.exec(sql);
    },
  };
}

function createPgPoolBackend(connectionString: string): RawPgBackend {
  const needsSsl =
    env.dbSsl ||
    connectionString.includes('sslmode=require') ||
    connectionString.includes('neon.tech') ||
    connectionString.includes('supabase.');
  const pool = new Pool({
    connectionString,
    ssl: needsSsl
      ? { rejectUnauthorized: process.env.DB_SSL_REJECT_UNAUTHORIZED === 'true' }
      : undefined,
    max: 20,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 10000,
  });
  const client = wrapPgQueryable(pool);
  return {
    kind: 'pg',
    pool,
    client,
    async withTransaction<T>(fn: (tx: DbClient) => Promise<T>): Promise<T> {
      const pgClient = await pool.connect();
      try {
        await pgClient.query('BEGIN');
        const result = await fn(wrapPgQueryable(pgClient));
        await pgClient.query('COMMIT');
        return result;
      } catch (err) {
        await pgClient.query('ROLLBACK').catch(() => undefined);
        throw err;
      } finally {
        pgClient.release();
      }
    },
    async close(): Promise<void> {
      await pool.end();
    },
  };
}

async function createPgliteBackend(dataDir?: string): Promise<RawPgBackend> {
  if (dataDir && dataDir !== ':memory:') {
    fs.mkdirSync(path.dirname(dataDir), { recursive: true });
    fs.mkdirSync(dataDir, { recursive: true });
  }
  const pglite = dataDir && dataDir !== ':memory:' ? await PGlite.create(dataDir) : await PGlite.create();
  const client = wrapPgliteQueryable(pglite);
  return {
    kind: 'pglite',
    pglite,
    client,
    async withTransaction<T>(fn: (tx: DbClient) => Promise<T>): Promise<T> {
      return pglite.transaction(async (tx) => fn(wrapPgliteQueryable(tx)));
    },
    async close(): Promise<void> {
      await pglite.close();
    },
  };
}

async function ensureBackend(): Promise<RawPgBackend> {
  if (activeBackend) return activeBackend;
  if (!initPromise) {
    initPromise = (async () => {
      const backend = env.databaseUrl
        ? createPgPoolBackend(env.databaseUrl)
        : await createPgliteBackend(env.pgliteDir);
      activeBackend = backend;
      return backend;
    })();
  }
  return initPromise;
}

export async function initDatabase(): Promise<DbClient> {
  const b = await ensureBackend();
  return b.client;
}

export async function initMemoryPgForTesting(): Promise<DbClient> {
  await closeDb();
  const backend = await createPgliteBackend(':memory:');
  activeBackend = backend;
  initPromise = Promise.resolve(backend);
  return backend.client;
}

export async function createStandaloneMemoryPgForTesting(): Promise<{ db: DbClient; close: () => Promise<void> }> {
  const backend = await createPgliteBackend(':memory:');
  return {
    db: backend.client,
    close: () => backend.close(),
  };
}

export function getDbEngineKind(): 'postgresql' | 'pglite' {
  if (activeBackend?.kind === 'pg' || Boolean(env.databaseUrl)) {
    return 'postgresql';
  }
  return 'pglite';
}

export function getDb(): DbClient {
  return {
    async query<T extends object = Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<T[]> {
      const b = await ensureBackend();
      return b.client.query<T>(sql, params);
    },
    async queryOne<T extends object = Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<T | undefined> {
      const b = await ensureBackend();
      return b.client.queryOne<T>(sql, params);
    },
    async run(sql: string, params: unknown[] = []): Promise<DbRunResult> {
      const b = await ensureBackend();
      return b.client.run(sql, params);
    },
    async exec(sql: string): Promise<void> {
      const b = await ensureBackend();
      return b.client.exec(sql);
    },
  };
}

export async function withTransaction<T>(fn: (tx: DbClient) => Promise<T>): Promise<T> {
  const b = await ensureBackend();
  return b.withTransaction(fn);
}

export async function closeDb(): Promise<void> {
  const b = activeBackend;
  activeBackend = null;
  initPromise = null;
  if (b) {
    await b.close();
  }
}
