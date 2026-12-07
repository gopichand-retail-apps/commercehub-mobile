import { createHash, randomBytes } from 'node:crypto';
import { hash, verify } from 'argon2';
import type { Pool, PoolClient } from 'pg';
import { ApiError, credentials } from './contracts.ts';
import { transaction } from './db.ts';

type Account = {
  id: string;
  username: string;
  businessId: string;
  siteId: string;
  role: 'owner' | 'agent' | 'supervisor';
  businessName: string;
  siteName: string;
  expiresAt: Date;
};

export type Principal = Account;
export const hashPassword = (password: string) =>
  hash(password, { memoryCost: 19456, timeCost: 2, parallelism: 1 });
export const checkPassword = verify;
export const digest = (value: string) => createHash('sha256').update(value).digest('hex');

export function sessionView(account: Account) {
  const { id, username, businessId, siteId, role, businessName, siteName, expiresAt } = account;
  return { id, username, businessId, siteId, role, businessName, siteName, expiresAt };
}

export const accountProfile = 'a.id, a.username, a.role, a.business_id AS "businessId", a.site_id AS "siteId", ' +
  'b.name AS "businessName", l.name AS "siteName"';
export const accountJoins = 'JOIN sf.businesses b ON b.id = a.business_id ' +
  'JOIN sf.sites l ON (l.business_id, l.id) = (a.business_id, a.site_id)';

export async function accountLock(client: PoolClient, id: string, shared = false) {
  const lock = shared ? 'pg_advisory_xact_lock_shared' : 'pg_advisory_xact_lock';
  await client.query('SELECT ' + lock + '(hashtextextended($1, 0))', ['account:' + id]);
}

export function tokenHashFrom(header: string | undefined) {
  if (!header || !/^Bearer [A-Za-z0-9_-]{43}$/.test(header)) {
    throw new ApiError(401, 'session_required');
  }
  return digest(header.slice(7));
}

export async function readPrincipal(client: PoolClient, tokenHash: string, signingOut: boolean): Promise<Principal> {
  const candidate = (await client.query<{ account_id: string }>(
    'SELECT account_id FROM sf.sessions WHERE token_hash = $1', [tokenHash],
  )).rows[0];
  if (!candidate) throw new ApiError(401, 'session_required');
  await accountLock(client, candidate.account_id, !signingOut);
  const result = await client.query<Account>(
    'SELECT ' + accountProfile + ', s.expires_at AS "expiresAt" FROM sf.sessions s ' +
      'JOIN sf.accounts a ON a.id = s.account_id ' + accountJoins +
      ' WHERE s.token_hash = $1 AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() AND a.enabled',
    [tokenHash],
  );
  const account = result.rows[0];
  if (!account) throw new ApiError(401, 'session_required');
  return account;
}

export function requireAgent(principal: Principal) {
  if (principal.role !== 'agent' && principal.role !== 'supervisor') {
    throw new ApiError(403, 'agent_required');
  }
}

export async function login(pool: Pool, input: unknown, dummyHash: string) {
  const { username, password } = credentials(input);
  const account = (await pool.query<{ id: string; password_hash: string }>(
    'SELECT id, password_hash FROM sf.accounts WHERE username = $1 AND enabled', [username],
  )).rows[0];
  if (!(await checkPassword(account?.password_hash ?? dummyHash, password)) || !account) {
    throw new ApiError(401, 'credentials_rejected');
  }
  return transaction(pool, async client => {
    await accountLock(client, account.id);
    const token = randomBytes(32).toString('base64url');
    const result = await client.query<Account>(
      'WITH issued AS (INSERT INTO sf.sessions (token_hash, account_id, expires_at) ' +
        "SELECT $1, id, clock_timestamp() + interval '8 hours' FROM sf.accounts " +
        'WHERE id = $2 AND enabled AND password_hash = $3 RETURNING account_id, expires_at) ' +
        'SELECT ' + accountProfile + ', i.expires_at AS "expiresAt" FROM issued i ' +
        'JOIN sf.accounts a ON a.id = i.account_id ' + accountJoins,
      [digest(token), account.id, account.password_hash],
    );
    if (!result.rows[0]) throw new ApiError(401, 'credentials_rejected');
    return { token, session: sessionView(result.rows[0]) };
  });
}

export async function revokeSession(client: PoolClient, tokenHash: string) {
  await client.query('UPDATE sf.sessions SET revoked_at = clock_timestamp() WHERE token_hash = $1',
    [tokenHash]);
}
