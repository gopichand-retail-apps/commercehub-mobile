import { randomBytes, randomUUID } from 'node:crypto';
import { createServer } from 'node:http';
import type { IncomingMessage } from 'node:http';
import { ApiError, listInput, uuid } from './contracts.ts';
import { accountLock, hashPassword, login, readPrincipal, revokeSession, sessionView, tokenHashFrom } from './identity.ts';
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
  throw new Error('Configure a valid local port and a 32-byte random hexadecimal cursor key.');
}
const pool = database('api');
const dummyHash = await hashPassword(randomBytes(32).toString('hex'));
const admit = admission(60_000, 240);
const admitLogin = admission(60_000, 24);
let active = 0;
let activeLogins = 0;

async function loginRequest(req: IncomingMessage) {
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
  const url = validateRequest(req, port);
  const path = url.pathname;
  const method = req.method;
  admit();
  if (method === 'GET' && (path === '/healthz' || path === '/readyz')) {
    if (path === '/readyz') await pool.query('SELECT 1 FROM sf.inbox_snapshot_cases LIMIT 0');
    return { status: 200, body: { status: 'ok' } };
  }
  if (method === 'POST' && path === '/v1/session') return loginRequest(req);
  const tokenHash = tokenHashFrom(oneHeader(req, 'authorization'));
  const creating = method === 'POST' && path === '/v1/cases';
  const match = /^\/v1\/cases\/([^/]+)(?:\/(actions|messages|history))?$/.exec(path);
  const caseId = match?.[1] && uuid.test(match[1]) ? match[1] : null;
  const resource = match?.[2];
  const work = method === 'POST' && caseId !== null && (resource === 'actions' || resource === 'messages');
  const input = creating || work ? await readBody(req) : undefined;
  return transaction(pool, async client => {
    // Logout takes an exclusive account lock before verifying the session. Other operations use a shared lock.
    if (method === 'DELETE' && path === '/v1/session') {
      const session = (await client.query<{ account_id: string }>(
        'SELECT account_id FROM sf.sessions WHERE token_hash = $1', [tokenHash],
      )).rows[0];
      if (session) await accountLock(client, session.account_id);
    }
    const principal = await readPrincipal(client, tokenHash);
    if (method === 'GET' && path === '/v1/session') return { status: 200, body: sessionView(principal) };
    if (method === 'DELETE' && path === '/v1/session') {
      await revokeSession(client, principal);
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
      return { status: 200, body: await siteAgents(client, principal) };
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

const server = createServer({ maxHeaderSize: 8192, requestTimeout: 8_000, headersTimeout: 5_000,
  keepAliveTimeout: 4_000, connectionsCheckingInterval: 1000 }, async (req, res) => {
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
});
server.maxConnections = 32;
server.setTimeout(10_000, socket => socket.destroy());
server.on('error', () => {
  console.error('SupportFlow API could not bind to its loopback port.');
  process.exitCode = 1;
  void pool.end();
  if (process.connected) process.disconnect();
});
server.listen(port, loopback, () => console.log('SupportFlow listening on http://127.0.0.1:' + port));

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
