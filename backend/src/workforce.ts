import { createRemoteJWKSet, errors, jwtVerify } from 'jose';
import type { PoolClient } from 'pg';
import { ApiError, uuid } from './contracts.ts';
import { accountLock, accountJoins, accountProfile } from './identity.ts';
import type { Principal } from './identity.ts';

export function workforceIssuer(input: string | undefined): string {
  if (!input || !/^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*(?::[1-9][0-9]{0,4})?\/auth\/v1$/.test(input)) {
    throw new Error('Configure the exact DNS HTTPS Supabase issuer ending in /auth/v1.');
  }
  const url = new URL(input);
  if (url.href !== input || url.hostname.length > 253) throw new Error('Invalid workforce issuer.');
  return input;
}

type WorkforceIdentity = { issuer: string; subject: string; sessionId: string; expiresAt: Date };
const sessionRequired = () => new ApiError(401, 'session_required');

export function verifyWorkforceToken(issuer: string) {
  const jwks = createRemoteJWKSet(new URL(issuer + '/.well-known/jwks.json'), { timeoutDuration: 2500 });
  return async (header: string | undefined): Promise<WorkforceIdentity> => {
    if (!header || header.length > 6144 || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(header)) {
      throw sessionRequired();
    }
    let claims;
    try {
      ({ payload: claims } = await jwtVerify(header.slice(7), jwks, {
        algorithms: ['ES256', 'RS256'], issuer, audience: 'authenticated',
        requiredClaims: ['sub', 'exp', 'iat', 'session_id'], maxTokenAge: '1h',
      }));
    } catch (error) {
      if (error instanceof errors.JWTClaimValidationFailed || error instanceof errors.JWTExpired ||
          error instanceof errors.JWSInvalid || error instanceof errors.JWTInvalid ||
          error instanceof errors.JWSSignatureVerificationFailed || error instanceof errors.JOSEAlgNotAllowed ||
          error instanceof errors.JWKSNoMatchingKey) throw sessionRequired();
      throw new ApiError(503, 'service_unavailable');
    }
    const { sub, session_id: sessionId, exp, amr } = claims;
    if (typeof sub !== 'string' || !uuid.test(sub) || typeof sessionId !== 'string' || !uuid.test(sessionId) ||
        typeof exp !== 'number' || claims.role !== 'authenticated' || claims.is_anonymous !== false ||
        claims.client_id !== undefined || !Array.isArray(amr) ||
        !amr.some(entry => entry && typeof entry === 'object' && entry.method === 'oauth')) {
      throw sessionRequired();
    }
    return { issuer, subject: sub, sessionId, expiresAt: new Date(exp * 1000) };
  };
}

export async function readWorkforcePrincipal(client: PoolClient, identity: WorkforceIdentity, signingOut: boolean) {
  const match = [identity.issuer, identity.subject];
  const link = (await client.query<{ account_id: string }>(
    'SELECT account_id FROM sf.workforce_identities WHERE issuer = $1 AND subject = $2', match,
  )).rows[0];
  if (!link) throw sessionRequired();
  await accountLock(client, link.account_id, !signingOut);
  const account = (await client.query<Omit<Principal, 'expiresAt'>>(
    'SELECT ' + accountProfile + ' FROM sf.workforce_identities w JOIN sf.accounts a ON a.id = w.account_id ' +
      accountJoins + " JOIN sf.installation i ON i.business_id = a.business_id" +
      " WHERE w.issuer = $1 AND w.subject = $2 AND w.unlinked_at IS NULL AND a.enabled AND a.role <> 'owner'" +
      ' AND $4 > clock_timestamp() AND NOT EXISTS (SELECT 1 FROM sf.workforce_signouts r' +
      ' WHERE r.issuer = w.issuer AND r.session_id = $3)',
    [...match, identity.sessionId, identity.expiresAt],
  )).rows[0];
  if (!account) throw sessionRequired();
  if (signingOut) await client.query(
    'INSERT INTO sf.workforce_signouts (issuer, session_id, account_id) VALUES ($1, $2, $3)',
    [identity.issuer, identity.sessionId, account.id],
  );
  return { ...account, expiresAt: identity.expiresAt };
}
