import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { readFile } from 'node:fs/promises';
import { createServer, request } from 'node:https';
import { join } from 'node:path';
import { setTimeout as pause } from 'node:timers/promises';
import { exportJWK, generateKeyPair, SignJWT } from 'jose';

const name = 'api.supportflow.test';
const tlsDir = process.env.SF_REHEARSAL_TLS_DIR;

const fixtureDns = `import dns from 'node:dns';
const lookup = dns.lookup;
dns.lookup = (name, ...args) => lookup(name === 'api.supportflow.test' ? '127.0.0.1' : name, ...args);`;

function tlsCall(port, ca, method, path, { token, body } = {}) {
  return new Promise((resolve, reject) => {
    const outgoing = request({ host: '127.0.0.1', port, servername: name, ca, method, path, timeout: 5000,
      headers: { Host: `${name}:${port}`, ...(token && { Authorization: `Bearer ${token}` }),
        ...(body && { 'Content-Type': 'application/json' }) },
    }, response => {
      let json = '';
      response.setEncoding('utf8').on('data', chunk => { json += chunk; });
      response.on('error', reject).on('end', () => {
        try { resolve({ status: response.statusCode, body: json ? JSON.parse(json) : null }); }
        catch (error) { reject(error); }
      });
    });
    outgoing.on('error', reject).on('timeout', () => outgoing.destroy(new Error('TLS fixture timeout')));
    outgoing.end(body && JSON.stringify(body));
  });
}

export async function checkWorkforce({ t, profile, port, url, stopApi, setup, dbQuery, agent, historical }) {
  await t.test('issuer guard accepts only the preapproved provider identity and rolls back unknown callbacks',
    () => dbQuery('admin', checkIssuerGuard));
  await t.test('workforce TLS session preserves a historical actor and enforces current grants and replay',
    { skip: !tlsDir }, async () => {
      const keyPath = join(tlsDir, 'server.key');
      const certPath = join(tlsDir, 'server.pem');
      const caPath = join(tlsDir, 'ca.pem');
      const [key, cert, ca] = await Promise.all([keyPath, certPath, caPath].map(path => readFile(path)));
      const { privateKey, publicKey } = await generateKeyPair('ES256');
      const wrongKey = (await generateKeyPair('ES256')).privateKey;
      const jwk = { ...await exportJWK(publicKey), kid: 'fixture', alg: 'ES256', use: 'sig' };
      const keys = createServer({ key, cert }, (req, res) => {
        if (req.url !== '/auth/v1/.well-known/jwks.json') { res.writeHead(404).end(); return; }
        res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ keys: [jwk] }));
      });
      keys.listen(0, '127.0.0.1');
      await once(keys, 'listening');
      const issuer = `https://${name}:${keys.address().port}/auth/v1`;
      const authEnv = { SF_AUTH_ISSUER: issuer, SF_AUTH_MODE: 'workforce' };
      let service;
      try {
        const subject = randomUUID();
        const session = randomUUID();
        const reference = { staffId: agent.id, subject };
        setup('link-workforce', reference, authEnv);
        setup('link-workforce', reference, authEnv, 'identity_already_linked');
        setup('link-workforce', { ...reference, subject: randomUUID() }, authEnv, 'identity_already_linked');
        setup('unlink-workforce', { ...reference, subject: randomUUID() }, authEnv, 'identity_unavailable');
        const app = spawn(process.execPath, ['--import', 'data:text/javascript,' + encodeURIComponent(fixtureDns),
          'src/main.ts'], { stdio: ['ignore', 'ignore', 'pipe', 'ipc'], env: { ...process.env, ...authEnv,
          NODE_EXTRA_CA_CERTS: caPath, SF_API_PROFILE: 'tls', SF_API_PORT: String(port),
          SF_API_ORIGIN: `https://${name}:${port}`, SF_TLS_CERT_FILE: certPath, SF_TLS_KEY_FILE: keyPath,
          SF_DATABASE_URL: url, SF_CURSOR_SECRET: profile.cursor } });
        service = app;
        const call = (method, path, options) => tlsCall(port, ca, method, path, options);
        await waitForTls(app, call);
        const claims = (overrides = {}, signer = privateKey) => new SignJWT({
          sub: subject, aud: 'authenticated', iss: issuer, session_id: session, role: 'authenticated',
          is_anonymous: false, amr: [{ method: 'oauth' }], email: 'agent@example.test',
          ...overrides,
        }).setProtectedHeader({ alg: 'ES256', kid: 'fixture' }).setIssuedAt()
          .setExpirationTime(overrides.exp ?? '5m').sign(signer);
        for (const token of [await claims({ sub: randomUUID() }), await claims({ aud: 'wrong' }),
          await claims({ iss: 'https://other.example.test/auth/v1' }), await claims({}, wrongKey),
          await claims({ exp: 1 }), await claims({ amr: [{ method: 'password' }] }), 'a'.repeat(43)]) {
          assert.equal((await call('GET', '/v1/session', { token })).status, 401);
        }
        assert.equal((await call('POST', '/v1/session', { body: { username: 'agent', password: 'unused' } })).status, 404);
        const token = await claims();
        const granted = await call('GET', '/v1/session', { token });
        assert.equal(granted.status, 200);
        assert.equal(granted.body.id, agent.id);
        assert.equal(granted.body.role, 'agent');
        const path = `/v1/cases/${historical.id}`;
        const thread = await call('GET', path + '/messages', { token });
        assert.equal(thread.status, 200);
        assert.equal(thread.body.items[0].senderId, agent.id);
        const replay = await call('POST', path + '/messages', { token, body: historical.message });
        assert.deepEqual(replay, { status: 200, body: historical.receipt });
        const writerCheck = await dbQuery('api', db => assert.rejects(db.query(
          'UPDATE sf.workforce_identities SET unlinked_at = now()'), { code: '42501' }));
        assert.equal(writerCheck, undefined);
        assert.equal((await call('DELETE', '/v1/session', { token })).status, 204);
        assert.equal((await call('GET', '/v1/session', { token: await claims() })).status, 401);
        const other = await claims({ session_id: randomUUID() });
        assert.equal((await call('GET', '/v1/session', { token: other })).status, 200);
        await dbQuery('owner', db => db.query('UPDATE sf.accounts SET enabled = false WHERE id = $1', [agent.id]));
        assert.equal((await call('POST', path + '/messages', { token: other, body: historical.message })).status, 401);
        await dbQuery('owner', db => db.query('UPDATE sf.accounts SET enabled = true WHERE id = $1', [agent.id]));
        setup('unlink-workforce', reference, authEnv);
        assert.equal((await call('GET', path, { token: other })).status, 401);
        await dbQuery('owner', async db => {
          const history = await db.query('SELECT actor_id FROM sf.case_events WHERE case_id = $1 ORDER BY revision',
            [historical.id]);
          assert.deepEqual(history.rows.map(row => row.actor_id), [agent.id, agent.id, agent.id]);
          const audit = await db.query("SELECT operation FROM sf.access_events WHERE operation LIKE '%Workforce' ORDER BY id");
          assert.deepEqual(audit.rows.map(row => row.operation), ['linkWorkforce', 'unlinkWorkforce']);
        });
      } finally {
        try { await stopApi(service); } finally { await new Promise(resolve => keys.close(resolve)); }
      }
    });
}

async function checkIssuerGuard(db) {
  // GoTrue's user and identity storage shape, isolated from the case tables and any hosted issuer.
  await db.query(`CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE supabase_auth_admin;
    CREATE SCHEMA auth AUTHORIZATION supabase_auth_admin;
    SET ROLE supabase_auth_admin;
    CREATE TABLE auth.users (id uuid PRIMARY KEY);
    CREATE TABLE auth.identities (user_id uuid REFERENCES auth.users, provider text, provider_id text,
      PRIMARY KEY (provider, provider_id));
    RESET ROLE;`);
  await db.query(await readFile(new URL('../issuer/closed-workforce.sql', import.meta.url), 'utf8'));
  const enrolled = randomUUID();
  const unknown = randomUUID();
  await db.query('INSERT INTO auth.users VALUES ($1)', [enrolled]);
  await db.query("INSERT INTO supportflow_workforce.approved_identities VALUES ($1, 'google', 'approved')", [enrolled]);
  await db.query('SET ROLE supabase_auth_admin');
  try {
    await assert.rejects(db.query("INSERT INTO auth.identities VALUES ($1, 'google', 'same-email')", [enrolled]),
      { code: '42501' });
    await db.query("INSERT INTO auth.identities VALUES ($1, 'google', 'approved')", [enrolled]);
    await db.query('BEGIN');
    await db.query('INSERT INTO auth.users VALUES ($1)', [unknown]);
    await assert.rejects(db.query("INSERT INTO auth.identities VALUES ($1, 'facebook', 'unknown')", [unknown]),
      { code: '42501' });
    await db.query('ROLLBACK');
    assert.deepEqual((await db.query('SELECT id FROM auth.users')).rows, [{ id: enrolled }]);
    assert.deepEqual((await db.query('SELECT provider_id FROM auth.identities')).rows, [{ provider_id: 'approved' }]);
  } finally {
    await db.query('RESET ROLE');
  }
}

async function waitForTls(app, call) {
  const errors = [];
  app.stderr.on('data', chunk => errors.push(String(chunk)));
  const deadline = Date.now() + 9000;
  while (Date.now() < deadline && app.exitCode === null) {
    try { if ((await call('GET', '/readyz')).status === 200) return; } catch {}
    await pause(100);
  }
  assert.fail('Workforce TLS API was not ready. ' + errors.join('').slice(0, 300));
}
