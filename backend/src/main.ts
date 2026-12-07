import { randomBytes, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import type { IncomingMessage, RequestListener } from 'node:http';
import { createServer as createTlsServer } from 'node:https';
import { ApiError, listInput, uuid } from './contracts.ts';
import { hashPassword, login, readPrincipal, revokeSession, sessionView, tokenHashFrom } from './identity.ts';
import { readWorkforcePrincipal, verifyWorkforceToken, workforceIssuer } from './workforce.ts';
import { database, loopback, transaction } from './db.ts';
import { createCase, listCases } from './cases.ts';
import { caseDetail, earlierCaseHistory } from './case-history.ts';
import { appendMessage, changeCase, siteAgents } from './case-commands.ts';
import { threadPage } from './thread.ts';
import { admission, oneHeader, readBody, validateRequest } from './http.ts';

const rawPort = process.env.SF_API_PORT ?? '54721';
const port = Number(rawPort);
const cursorKey = process.env.SF_CURSOR_SECRET ?? '';
if (!/^\d{4,5}$/.test(rawPort) || port < 1024 || port > 65535 || !/^[0-9a-f]{64}$/.test(cursorKey)) {
  throw new Error('Configure a valid listener port and a 32-byte random hexadecimal cursor key.');
}
const profile = process.env.SF_API_PROFILE ?? 'local';
if (profile !== 'local' && profile !== 'tls') throw new Error('Unknown SupportFlow API profile.');
const bind = process.env.SF_API_BIND ?? loopback;
if (bind !== loopback && !(profile === 'tls' && bind === '0.0.0.0')) {
  throw new Error('Non-loopback SupportFlow listeners require the TLS profile.');
}
const authMode = process.env.SF_AUTH_MODE ?? (profile === 'local' ? 'local' : 'workforce');
const verifyWorkforce = authMode === 'workforce' && profile === 'tls'
  ? verifyWorkforceToken(workforceIssuer(process.env.SF_AUTH_ISSUER)) : null;
if (!verifyWorkforce && (authMode !== 'local' || bind !== loopback ||
    process.env.SF_AUTH_ISSUER !== undefined || (process.env.SF_DATABASE_PROFILE ?? 'local') !== 'local')) {
  throw new Error('Password access is restricted to the synthetic loopback profile.');
}
const httpsOrigin = process.env.SF_API_ORIGIN ?? '';
const originPattern = /^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?(?::[1-9][0-9]{0,4})?$/;
if (profile === 'tls' && !originPattern.test(httpsOrigin)) throw new Error('Configure the SupportFlow HTTPS origin.');
const origin = new URL(profile === 'tls' ? httpsOrigin : `http://${loopback}:${port}`);
if (origin.hostname.length > 253) throw new Error('Invalid SupportFlow origin hostname.');
function tlsFile(name: string) {
  try { return readFileSync(process.env[name] ?? ''); }
  catch { throw new Error(`Configure a readable ${name} file.`); }
}
const tls = profile === 'tls' ? {
  cert: tlsFile('SF_TLS_CERT_FILE'), key: tlsFile('SF_TLS_KEY_FILE'), minVersion: 'TLSv1.2' as const,
} : undefined;
const pool = database('api');
const dummyHash = verifyWorkforce ? null : await hashPassword(randomBytes(32).toString('hex'));
const admit = admission(60_000, 240);
const admitLogin = admission(60_000, 24);
let active = 0;
let activeLogins = 0;

async function loginRequest(req: IncomingMessage) {
  if (!dummyHash) throw new ApiError(404, 'route_unavailable');
  admitLogin();
  if (activeLogins >= 2) throw new ApiError(429, 'try_later');
  activeLogins++;
  try {
    return { status: 201, body: await login(pool, await readBody(req), dummyHash) };
  } finally {
    activeLogins--;
  }
}

async function route(req: IncomingMessage) {
  const url = validateRequest(req, origin);
  const path = url.pathname;
  const method = req.method;
  admit();
  if (method === 'GET' && (path === '/healthz' || path === '/readyz')) {
    if (path === '/readyz') await pool.query('SELECT reuse_key, membership_digest FROM sf.inbox_snapshots LIMIT 0');
    if (path === '/readyz' && verifyWorkforce) await pool.query('SELECT subject FROM sf.workforce_identities LIMIT 0');
    return { status: 200, body: { status: 'ok' } };
  }
  if (method === 'POST' && path === '/v1/session') return loginRequest(req);
  const header = oneHeader(req, 'authorization');
  const workforce = verifyWorkforce ? await verifyWorkforce(header) : null;
  const tokenHash = workforce ? null : tokenHashFrom(header);
  const signingOut = method === 'DELETE' && path === '/v1/session';
  const creating = method === 'POST' && path === '/v1/cases';
  const match = /^\/v1\/cases\/([^/]+)(?:\/(actions|messages|history))?$/.exec(path);
  const caseId = match?.[1] && uuid.test(match[1]) ? match[1] : null;
  const resource = match?.[2];
  const work = method === 'POST' && caseId !== null && (resource === 'actions' || resource === 'messages');
  const input = creating || work ? await readBody(req) : undefined;
  return transaction(pool, async client => {
    const principal = workforce
      ? await readWorkforcePrincipal(client, workforce, signingOut)
      : await readPrincipal(client, tokenHash!, signingOut);
    if (method === 'GET' && path === '/v1/session') return { status: 200, body: sessionView(principal) };
    if (signingOut) {
      if (tokenHash) await revokeSession(client, tokenHash);
      return { status: 204, body: null };
    }
    if (creating) {
      const result = await createCase(client, principal, oneHeader(req, 'idempotency-key'), input);
      return { status: result.replay ? 200 : 201, body: result.item };
    }
    if (method === 'GET' && path === '/v1/cases') {
      return { status: 200, body: await listCases(client, principal, listInput(url.searchParams), cursorKey) };
    }
    if (method === 'GET' && path === '/v1/site/agents') {
      return { status: 200, body: await siteAgents(client, principal, url.searchParams, cursorKey) };
    }
    if (caseId !== null && resource === 'messages') {
      if (method === 'GET') {
        return { status: 200, body: await threadPage(client, principal, caseId, url.searchParams, cursorKey) };
      }
      if (method === 'POST') {
        const result = await appendMessage(client, principal, caseId, input);
        return { status: result.replay ? 200 : 201, body: result.response };
      }
    }
    if (caseId !== null && resource === 'actions' && method === 'POST') {
      const result = await changeCase(client, principal, caseId, oneHeader(req, 'idempotency-key'), input);
      return { status: 200, body: result.response };
    }
    if (caseId !== null && !resource && method === 'GET') {
      return { status: 200, body: await caseDetail(client, principal, caseId, cursorKey) };
    }
    if (caseId !== null && resource === 'history' && method === 'GET') {
      return { status: 200, body: await earlierCaseHistory(client, principal, caseId, url.searchParams, cursorKey) };
    }
    throw new ApiError(404, 'route_unavailable');
  });
}

const options = { maxHeaderSize: 8192, requestTimeout: 8_000, headersTimeout: 5_000,
  keepAliveTimeout: 4_000, connectionsCheckingInterval: 1000 };
const respond: RequestListener = async (req, res) => {
  const correlationId = randomUUID();
  const started = performance.now();
  let status = 500;
  active++;
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Correlation-Id', correlationId);
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  try {
    if (active > 16) throw new ApiError(429, 'try_later');
    const result = await route(req);
    status = result.status;
    res.statusCode = status;
    res.end(status === 204 ? undefined : JSON.stringify(result.body));
  } catch (error) {
    const known = error instanceof ApiError;
    status = known ? error.status : 503;
    res.statusCode = status;
    if (!req.readableEnded) res.setHeader('Connection', 'close');
    if (status === 429) res.setHeader('Retry-After', '60');
    res.end(JSON.stringify({
      code: known ? error.code : 'service_unavailable',
      message: known ? 'The request could not be completed.' : 'SupportFlow is unavailable.',
      fields: known ? error.fields : undefined, correlationId,
    }));
  } finally {
    active--;
    console.log(JSON.stringify({ correlationId, status, durationMs: Math.round(performance.now() - started),
      apiVersion: 'v1' }));
  }
};
const server = tls
  ? createTlsServer({ ...options, ...tls, handshakeTimeout: 5_000 }, respond)
  : createServer(options, respond);
server.maxConnections = 32;
server.setTimeout(10_000, socket => socket.destroy());
server.on('error', () => {
  console.error('SupportFlow API could not bind to its configured listener.');
  process.exitCode = 1;
  void pool.end();
  if (process.connected) process.disconnect();
});
server.listen(port, bind, () => console.log('SupportFlow listening for ' + origin.origin));

let closing = false;
function shutdown() {
  if (closing) return;
  closing = true;
  server.close(async () => {
    await pool.end();
    if (process.connected) process.disconnect();
  });
}
process.once('SIGINT', shutdown);
process.once('SIGTERM', shutdown);
// A parent that owns this process can request graceful shutdown on Windows.
if (process.send) {
  process.on('message', command => {
    if (command === 'shutdown') shutdown();
  });
}
