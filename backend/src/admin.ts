import { randomUUID } from 'node:crypto';
import type { Pool, PoolClient } from 'pg';
import { accountLock, checkPassword, hashPassword } from './identity.ts';
import { ApiError, boundedText, credentials, object, uuid } from './contracts.ts';
import { transaction } from './db.ts';

type LocalAccount = { id: string; business_id: string; site_id: string; password_hash: string };

function adminError(code: string): never {
  throw new ApiError(400, code);
}

async function accessEvent(client: PoolClient, actor: string, target: string, event: string) {
  await client.query('INSERT INTO sf.access_events (actor_id, target_id, operation) VALUES ($1, $2, $3)',
    [actor, target, event]);
}

export async function bootstrap(pool: Pool, input: unknown) {
  const { owner, business, site } = object(input, ['owner', 'business', 'site']);
  const name = boundedText(business, 1, 80);
  const siteName = boundedText(site, 1, 80);
  const { username, password } = credentials(owner);
  if (!name || !siteName) adminError('invalid_business_or_site');
  const passwordHash = await hashPassword(password);
  return transaction(pool, async client => {
    await client.query('SELECT pg_advisory_xact_lock(170101)');
    if ((await client.query('SELECT 1 FROM sf.installation')).rowCount) adminError('already_enrolled');
    const businessId = randomUUID();
    const siteId = randomUUID();
    const ownerId = randomUUID();
    await client.query('INSERT INTO sf.businesses VALUES ($1, $2)', [businessId, name]);
    await client.query('INSERT INTO sf.sites VALUES ($1, $2, $3)', [businessId, siteId, siteName]);
    await client.query('INSERT INTO sf.installation (business_id) VALUES ($1)', [businessId]);
    await client.query(
      'INSERT INTO sf.accounts (id, username, password_hash, business_id, site_id, role) ' +
        "VALUES ($1, $2, $3, $4, $5, 'owner')", [ownerId, username, passwordHash, businessId, siteId],
    );
    await accessEvent(client, ownerId, ownerId, 'bootstrap');
    return { businessId, siteId };
  });
}

async function authorizedOwner(pool: Pool, input: unknown) {
  const { username, password } = credentials(input);
  const owner = (await pool.query<LocalAccount>(
    "SELECT a.* FROM sf.accounts a JOIN sf.installation i USING (business_id) WHERE username = $1 AND role = 'owner' AND enabled",
    [username],
  )).rows[0];
  if (!owner || !(await checkPassword(owner.password_hash, password))) adminError('owner_credentials_rejected');
  return owner;
}

export async function manageAgent(pool: Pool, mode: 'enroll' | 'revoke' | 'recover', input: unknown) {
  const { owner, agent, role = 'agent' } = object(input, mode === 'enroll' ? ['owner', 'agent', 'role'] : ['owner', 'agent']);
  if (role !== 'agent' && role !== 'supervisor') adminError('invalid_role');
  const actor = await authorizedOwner(pool, owner);
  const { username, password } = mode === 'revoke'
    ? { username: object(agent, ['username']).username, password: null } : credentials(agent);
  if (typeof username !== 'string') adminError('invalid_agent_username');
  const passwordHash = password === null ? null : await hashPassword(password);

  return transaction(pool, async client => {
    if (mode === 'enroll') {
      const id = randomUUID();
      const result = await client.query(
        'INSERT INTO sf.accounts (id, username, password_hash, business_id, site_id, role) ' +
          'VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (username) DO NOTHING',
        [id, username, passwordHash, actor.business_id, actor.site_id, role],
      );
      if (result.rowCount !== 1) adminError('username_unavailable');
      await accessEvent(client, actor.id, id, mode);
      return { id };
    }

    const target = (await client.query<{ id: string }>(
      "SELECT id FROM sf.accounts WHERE username = $1 AND business_id = $2 AND site_id = $3 AND role <> 'owner'",
      [username, actor.business_id, actor.site_id],
    )).rows[0];
    if (!target) adminError('agent_unavailable');
    await accountLock(client, target.id);
    if (mode === 'revoke') {
      await client.query('UPDATE sf.accounts SET enabled = false WHERE id = $1', [target.id]);
    } else {
      const result = await client.query('UPDATE sf.accounts SET password_hash = $2 WHERE id = $1 AND enabled',
        [target.id, passwordHash]);
      if (result.rowCount !== 1) adminError('agent_unavailable');
    }
    await client.query('UPDATE sf.sessions SET revoked_at = clock_timestamp() WHERE account_id = $1 AND revoked_at IS NULL',
      [target.id]);
    await accessEvent(client, actor.id, target.id, mode);
    return { id: target.id };
  });
}

export async function manageWorkforceIdentity(pool: Pool, issuer: string, linking: boolean, input: unknown) {
  const { owner, staffId, subject } = object(input, ['owner', 'staffId', 'subject']);
  if (typeof staffId !== 'string' || !uuid.test(staffId) || typeof subject !== 'string' || !uuid.test(subject)) {
    adminError('invalid_workforce_identity');
  }
  const actor = await authorizedOwner(pool, owner);
  return transaction(pool, async client => {
    await accountLock(client, actor.id, true);
    await accountLock(client, staffId);
    const eligible = await client.query(
      "SELECT 1 FROM sf.accounts a JOIN sf.accounts o USING (business_id, site_id)" +
      " WHERE a.id = $1 AND a.role <> 'owner' AND (a.enabled OR NOT $4) AND o.id = $2" +
      " AND o.enabled AND o.role = 'owner' AND o.password_hash = $3",
      [staffId, actor.id, actor.password_hash, linking],
    );
    if (eligible.rowCount !== 1) adminError('agent_unavailable');
    const result = linking
      ? await client.query('INSERT INTO sf.workforce_identities (issuer, subject, account_id)' +
          ' VALUES ($1, $2, $3) ON CONFLICT DO NOTHING', [issuer, subject, staffId])
      : await client.query('UPDATE sf.workforce_identities SET unlinked_at = clock_timestamp()' +
          ' WHERE issuer = $1 AND subject = $2 AND account_id = $3 AND unlinked_at IS NULL',
        [issuer, subject, staffId]);
    if (result.rowCount !== 1) adminError(linking ? 'identity_already_linked' : 'identity_unavailable');
    await accessEvent(client, actor.id, staffId, linking ? 'linkWorkforce' : 'unlinkWorkforce');
    return { id: staffId };
  });
}
