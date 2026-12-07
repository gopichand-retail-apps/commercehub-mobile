import { readFileSync } from 'node:fs';
import { Pool } from 'pg';
import type { PoolClient } from 'pg';

export const loopback = '127.0.0.1';

export function database(role: 'owner' | 'api') {
  const profile = process.env.SF_DATABASE_PROFILE ?? 'local';
  let url: URL;
  try { url = new URL(process.env.SF_DATABASE_URL ?? 'invalid:'); }
  catch { throw new Error('Configure a valid SupportFlow database URL.'); }
  const local = profile === 'local' && url.hostname === loopback && url.port !== '' &&
    /^\/supportflow_(local|(?:test|restore)_[a-z\d]{8,32})$/.test(url.pathname);
  const remote = profile === 'tls' && /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(url.hostname) &&
    url.hostname.length <= 253 &&
    /^\/supportflow_(staging|production)$/.test(url.pathname);
  if ((!local && !remote) || url.protocol !== 'postgresql:' ||
      url.username !== 'supportflow_' + role || !url.password || url.search || url.hash) {
    throw new Error(profile === 'local'
      ? 'Configure the dedicated loopback SupportFlow database and role.'
      : 'Configure a dedicated TLS SupportFlow database and role.');
  }
  const caFile = process.env.SF_DATABASE_CA_FILE;
  const pool = new Pool({
    connectionString: url.href,
    ssl: remote ? { rejectUnauthorized: true, ca: caFile ? readFileSync(caFile) : undefined } : false,
    max: 6, idleTimeoutMillis: 10_000,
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
