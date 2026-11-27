import { Pool } from 'pg';
import type { PoolClient } from 'pg';

export const loopback = '127.0.0.1';

export function database(role: 'owner' | 'api') {
  const url = new URL(process.env.SF_DATABASE_URL ?? 'invalid:');
  const validDatabase = /^\/supportflow_(local|(?:test|restore)_[a-z\d]{8,32})$/.test(url.pathname);
  if (url.protocol !== 'postgresql:' || url.hostname !== loopback || !url.port ||
      url.username !== 'supportflow_' + role || !url.password || !validDatabase || url.search || url.hash) {
    throw new Error('Set SF_DATABASE_URL to the dedicated loopback SupportFlow database for this process.');
  }
  const pool = new Pool({
    connectionString: url.href, max: 6, idleTimeoutMillis: 10_000,
    connectionTimeoutMillis: 2_000, statement_timeout: 3_000, lock_timeout: 2_500,
    application_name: 'supportflow-' + role,
  });
  pool.on('error', () => console.error('SupportFlow database connection closed.'));
  return pool;
}

export async function transaction<T>(pool: Pool, run: (client: PoolClient) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  let broken = false;
  try {
    await client.query('BEGIN');
    const result = await run(client);
    await client.query('COMMIT');
    return result;
  } catch (error) {
    try {
      await client.query('ROLLBACK');
    } catch {
      broken = true;
    }
    throw error;
  } finally {
    client.release(broken);
  }
}
