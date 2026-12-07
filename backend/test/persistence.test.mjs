import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { createCipheriv, createDecipheriv, randomBytes, randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { test } from 'node:test';
import { Client } from 'pg';
import { encodeCursor } from '../src/cursor.ts';
import { digest, hashPassword } from '../src/identity.ts';
import { checkCaseWork } from './work-checks.mjs';
import { checkLargeRoster, checkLongThread } from './deep-review-checks.mjs';
import { checkHandover } from './handover-checks.mjs';
import { checkWorkforce } from './workforce-checks.mjs';
import {
  createProfile, dbUrl, freePort, hex, initializeDatabase, runPg, startPostgres, stopPostgres,
} from '../tools/local-postgres.mjs';

const bin = process.env.SF_PG_BIN;
const owner = { username: 'synthetic.owner', password: hex() };
const first = { username: 'synthetic.alpha', password: hex() };
const second = { username: 'synthetic.beta', password: hex() };
const outsider = { username: 'synthetic.other', password: hex() };
const otherSite = { username: 'synthetic.site', password: hex() };
const supervisor = { username: 'synthetic.supervisor', password: hex() };
const input = { subject: 'Cracked display carton', category: 'product', priority: 'high', orderReference: 'DEMO-42' };

function setup(profile, command, input, expected = 0, options = {}) {
  const result = spawnSync(process.execPath, ['src/setup.ts', command, ...(options.target ? [options.target] : [])], {
    input: input === undefined ? undefined : JSON.stringify(input),
    env: { ...process.env, ...options.env, SF_DATABASE_URL: dbUrl(profile, 'owner', options.db) }, encoding: 'utf8',
  });
  assert.equal(result.status, expected, result.stderr);
  return expected === 0 ? JSON.parse(result.stdout) : result.stderr.trim();
}

async function databaseQuery(profile, role, callback, db) {
  const client = new Client({ connectionString: dbUrl(profile, role, db) });
  await client.connect();
  try { return await callback(client); } finally { await client.end(); }
}

async function seedDeniedAccounts(profile, scope) {
  return databaseQuery(profile, 'owner', async db => {
    const tenantId = randomUUID();
    const siteId = randomUUID();
    const sameTenantSite = randomUUID();
    await db.query("INSERT INTO sf.businesses VALUES ($1, 'Other synthetic business')", [tenantId]);
    await db.query("INSERT INTO sf.sites VALUES ($1, $2, 'Other synthetic site'), ($3, $4, 'Another synthetic site')",
      [tenantId, siteId, scope.businessId, sameTenantSite]);
    for (const [user, tenant, site] of [[outsider, tenantId, siteId], [otherSite, scope.businessId, sameTenantSite]]) {
      await db.query(
        "INSERT INTO sf.accounts VALUES ($1, $2, $3, $4, $5, 'agent', true)",
        [randomUUID(), user.username, await hashPassword(user.password), tenant, site],
      );
    }
  });
}

async function stopApi(api) {
  if (!api || api.exitCode !== null || api.signalCode !== null) return;
  const stopped = once(api, 'exit');
  api.send('shutdown', error => { if (error) api.kill(); });
  const stopDeadline = setTimeout(() => api.kill(), 3000);
  try { await stopped; } finally { clearTimeout(stopDeadline); }
}

function startApi(profile, db) {
  // A fatal native crash leaves a diagnostic report instead of only an exit status such as 0xC0000409.
  return spawn(process.execPath, ['--report-on-fatalerror', '--report-directory=' +
    fileURLToPath(new URL('../../.runtime/' + profile.name + '/', import.meta.url)), 'src/main.ts'], {
    stdio: ['ignore', 'ignore', 'pipe', 'ipc'],
    env: { ...process.env, SF_DATABASE_URL: dbUrl(profile, 'api', db),
      SF_API_PORT: String(profile.apiPort), SF_CURSOR_SECRET: profile.cursor },
  });
}

async function request(base, method, path, { token, data, key, headers = {}, expected = 200 } = {}) {
  const response = await fetch(base + path, {
    method, headers: { ...(token && { Authorization: 'Bearer ' + token }),
      ...(key && { 'Idempotency-Key': key }), ...(data !== undefined && { 'Content-Type': 'application/json' }),
      ...headers },
    body: data === undefined ? undefined : JSON.stringify(data), signal: AbortSignal.timeout(5000),
  });
  const body = response.status === 204 ? null : await response.json();
  if (expected !== null) assert.equal(response.status, expected, JSON.stringify(body));
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.match(response.headers.get('x-correlation-id') ?? '', /^[a-f0-9-]{36}$/);
  if (response.status >= 400) assert.equal(body.correlationId, response.headers.get('x-correlation-id'));
  return { status: response.status, body };
}

async function waitReady(api, base) {
  const deadline = Date.now() + 15_000;
  const errors = [];
  api.stderr.on('data', chunk => errors.push(String(chunk)));
  while (Date.now() < deadline && api.exitCode === null && api.signalCode === null) {
    try {
      if ((await fetch(base + '/readyz', { signal: AbortSignal.timeout(600) })).ok) return;
    } catch {
      // This is an isolated process startup probe.
    }
    await delay(80);
  }
  assert.fail(`API never became ready (exit: ${api.exitCode}, signal: ${api.signalCode}). ` +
    errors.join('').slice(0, 500));
}

const session = (base, data, expected = 201) =>
  request(base, 'POST', '/v1/session', { data, expected }).then(result => result.body);

test('P0 uses real PostgreSQL and independent staff sessions, including restart and restored backup',
  { timeout: 240_000 }, async t => {
    assert.ok(bin, 'Set SF_PG_BIN to the verified portable PostgreSQL bin folder');
    const name = 'supportflow_test_' + randomUUID().slice(0, 8);
    const profile = await createProfile(bin, name, await freePort(0), await freePort(0));
    const base = 'http://127.0.0.1:' + profile.apiPort;
    let api;
    let origin;
    let primary;
    let receipt;
    const firstOperation = randomUUID();
    try {
      await startPostgres(bin, profile);
      await initializeDatabase(profile);
      await t.test('first-owner enrollment runs once and the runtime role cannot change grants or schema', async () => {
        setup(profile, 'migrate');
        setup(profile, 'migrate');
        const intake = { owner, business: 'Synthetic Support Desk', site: 'North Desk' };
        origin = setup(profile, 'bootstrap', intake);
        assert.equal(setup(profile, 'bootstrap', intake, 1), 'already_enrolled');
        assert.equal(setup(profile, 'enroll', { owner: first, agent: second }, 1), 'owner_credentials_rejected');
        setup(profile, 'enroll', { owner, agent: first });
        setup(profile, 'enroll', { owner, agent: second });
        setup(profile, 'enroll', { owner, agent: supervisor, role: 'supervisor' });
        assert.equal(setup(profile, 'enroll', { owner, agent: first }, 1), 'username_unavailable');
        assert.equal(setup(profile, 'revoke', { owner, agent: { username: owner.username } }, 1), 'agent_unavailable');
        await databaseQuery(profile, 'api',
          db => assert.rejects(db.query('UPDATE sf.accounts SET enabled = false'), { code: '42501' }));
        await seedDeniedAccounts(profile, origin);
      });

      api = startApi(profile);
      await waitReady(api, base);
      await t.test('HTTP enforces loopback, auth, role, input bounds and atomic replay', async () => {
        await request(base, 'GET', '/healthz');
        await request(base, 'GET', '/v1/cases', { expected: 401 });
        await request(base, 'GET', '/v1/session',
          { token: Buffer.from(hex(), 'hex').toString('base64url'), expected: 401 });
        await request(base, 'GET', '/readyz', { headers: { Origin: 'https://example.invalid' }, expected: 403 });
        await request(base, 'POST', '/v1/session', { data: { ...first, password: hex() }, expected: 401 });
        await request(base, 'POST', '/v1/session',
          { data: { username: 'synthetic.nonmember', password: hex() }, expected: 401 });
        await request(base, 'POST', '/v1/session', { data: { ...first, password: 'x'.repeat(4300) }, expected: 413 });
        const ownerLogin = await session(base, owner);
        await request(base, 'GET', '/v1/cases', { token: ownerLogin.token, expected: 403 });
        primary = await session(base, first);
        const token = primary.token;
        assert.equal(primary.session.siteId, origin.siteId);
        assert.deepEqual((await request(base, 'GET', '/v1/cases', { token })).body, { items: [], nextCursor: null });
        await request(base, 'POST', '/v1/cases', { token, key: firstOperation, data: { ...input, creatorId: 'x' }, expected: 400 });
        await request(base, 'POST', '/v1/cases', { token, key: firstOperation, data: { ...input, subject: 'x' }, expected: 422 });
        await request(base, 'POST', '/v1/cases', { token, data: input, expected: 400 });
        const pair = await Promise.all([1, 2].map(() => request(base, 'POST', '/v1/cases',
          { token, key: firstOperation, data: input, expected: null })));
        assert.deepEqual(pair.map(result => result.status).sort(), [200, 201]);
        assert.deepEqual(pair[0].body, pair[1].body);
        receipt = pair[0].body;
        assert.equal(receipt.creatorId, primary.session.id);
        assert.equal(receipt.status, 'open');
        assert.equal(receipt.revision, 1);
        await request(base, 'POST', '/v1/cases',
          { token, key: firstOperation, data: { ...input, priority: 'low' }, expected: 409 });
        const detail = (await request(base, 'GET', '/v1/cases/' + receipt.id, { token })).body;
        assert.deepEqual(detail.item, receipt);
        assert.equal(detail.events.length, 1);
        assert.equal(detail.events[0].kind, 'created');
        await request(base, 'GET', '/v1/cases/' + randomUUID(), { token, expected: 404 });
      });

      await t.test('a password change racing with a verified login prevents stale session issuance', async () => {
        const account = { username: 'synthetic.rotation', password: hex() };
        const replacement = hex();
        const hash = await hashPassword(replacement);
        const { id } = setup(profile, 'enroll', { owner, agent: account });
        await databaseQuery(profile, 'owner', async db => {
          await db.query('BEGIN');
          await db.query('SELECT pg_advisory_xact_lock(hashtextextended($1, 0))', ['account:' + id]);
          const racingLogin = request(base, 'POST', '/v1/session', { data: account, expected: null });
          try {
            const deadline = Date.now() + 1800;
            let blocked = false;
            do {
              const row = (await db.query('SELECT EXISTS(SELECT 1 FROM pg_locks l WHERE l.locktype = ' +
                "'advisory' AND NOT l.granted AND pg_backend_pid() = ANY(pg_blocking_pids(l.pid))) AS blocked")).rows[0];
              blocked = row.blocked;
              if (!blocked) await delay(15);
            } while (!blocked && Date.now() < deadline);
            assert.ok(blocked, 'Login must reach the account lock after password verification');
            await db.query('UPDATE sf.accounts SET password_hash = $2 WHERE id = $1', [id, hash]);
            await db.query('COMMIT');
          } finally {
            await db.query('ROLLBACK');
            const response = await racingLogin;
            assert.equal(response.status, 401);
            assert.equal(response.body.code, 'credentials_rejected');
          }
        });
        assert.equal((await session(base, { ...account, password: replacement })).session.id, id);
      });

      await t.test('an event write failure rolls back the case and its receipt', async () => {
        const key = randomUUID();
        const failedSubject = 'Synthetic transaction rollback';
        await databaseQuery(profile, 'owner',
          db => db.query('REVOKE INSERT ON sf.case_events FROM supportflow_api'));
        try {
          const data = { ...input, subject: failedSubject };
          const rejected = await request(base, 'POST', '/v1/cases',
            { token: primary.token, key, data, expected: 503 });
          assert.equal(rejected.body.code, 'service_unavailable');
          await databaseQuery(profile, 'owner', async db => {
            const cases = await db.query('SELECT id FROM sf.cases WHERE subject = $1', [failedSubject]);
            const receipts = await db.query('SELECT case_id FROM sf.case_receipts WHERE operation_id = $1', [key]);
            assert.equal(cases.rowCount, 0);
            assert.equal(receipts.rowCount, 0);
          });
        } finally {
          await databaseQuery(profile, 'owner',
            db => db.query('GRANT INSERT ON sf.case_events TO supportflow_api'));
        }
        await request(base, 'POST', '/v1/cases', { token: primary.token, key,
          data: { ...input, subject: 'Synthetic transaction recovered' }, expected: 201 });
      });

      await stopApi(api);
      await stopPostgres(bin, profile);
      await startPostgres(bin, profile);
      api = startApi(profile);
      await waitReady(api, base);

      await t.test('a second employee reads the identical record after API and database restart', async () => {
        const token = (await session(base, second)).token;
        const restoredSession = (await request(base, 'GET', '/v1/session', { token: primary.token })).body;
        assert.equal(restoredSession.id, primary.session.id);
        const replay = await request(base, 'POST', '/v1/cases',
          { token: primary.token, key: firstOperation, data: input });
        assert.deepEqual(replay.body, receipt);
        const detail = await request(base, 'GET', '/v1/cases/' + receipt.id, { token });
        assert.deepEqual(detail.body.item, receipt);
        for (const { token: outside } of await Promise.all([session(base, outsider), session(base, otherSite)])) {
          assert.deepEqual((await request(base, 'GET', '/v1/cases', { token: outside })).body.items, []);
          await request(base, 'GET', '/v1/cases/' + receipt.id, { token: outside, expected: 404 });
        }
      });

      await checkCaseWork({
        test: t.test.bind(t), base, request, agent: primary, peer: await session(base, second),
        supervisor: await session(base, supervisor), outsider: await session(base, outsider),
        project: id => databaseQuery(profile, 'api', async db => (await db.query(
          'SELECT id, public_sequence AS position, plain_text, corrects_message_id FROM sf.case_public_thread ' +
          'WHERE business_id = $1 AND site_id = $2 AND case_id = $3 ORDER BY public_sequence',
          [origin.businessId, origin.siteId, id],
        )).rows),
      });

      const lead = await session(base, supervisor);
      const reviewContext = {
        base, request, site: origin, agent: primary, lead,
        ownerQuery: callback => databaseQuery(profile, 'owner', callback),
        otherSiteUsername: otherSite.username,
      };
      await t.test('supervisor can find staff 68 and reconcile a lost assignment reply', () =>
        checkLargeRoster(reviewContext));
      await t.test('latest and earlier staff pages cover 152 messages while the SQL public projection stays scoped', () =>
        checkLongThread(reviewContext));

      await checkHandover({
        ...reviewContext, test: t.test.bind(t), site: origin,
        apiQuery: callback => databaseQuery(profile, 'api', callback),
      });

      await t.test('measures a 50-case synthetic inbox page on loopback', async diagnostic => {
        await databaseQuery(profile, 'owner', db => db.query(
          'INSERT INTO sf.cases (id, business_id, site_id, creator_id, subject, category, priority) ' +
          "SELECT gen_random_uuid(), $1, $2, $3, 'Synthetic page case ' || position, 'other', 'normal' " +
          'FROM generate_series(1, 60) AS position', [origin.businessId, origin.siteId, primary.session.id],
        ));
        const path = '/v1/cases?q=synthetic%20page%20case&limit=50';
        const read = () => request(base, 'GET', path, { token: primary.token });
        for (let index = 0; index < 3; index++) await read();
        const samples = [];
        for (let index = 0; index < 25; index++) {
          const started = performance.now();
          const page = await read();
          assert.equal(page.body.items.length, 50);
          samples.push(performance.now() - started);
        }
        samples.sort((a, b) => a - b);
        const p50 = samples[12].toFixed(1);
        const p95 = samples[23].toFixed(1);
        diagnostic.diagnostic('Windows loopback, 60 matching records, 3 warm-ups, 25 HTTP samples: p50=' +
          p50 + 'ms p95=' + p95 + 'ms.');
      });

      await stopApi(api);
      api = startApi(profile);
      await waitReady(api, base);
      await t.test('20 opens of a 10,000-case inbox retain one set of remaining positions', async diagnostic => {
        const scope = [origin.businessId, origin.siteId, primary.session.id];
        await databaseQuery(profile, 'owner', db => db.query(`
          INSERT INTO sf.cases (id, business_id, site_id, creator_id, subject, category, priority, updated_at)
          SELECT gen_random_uuid(), $1, $2, $3, 'Synthetic large inbox ' || n, 'other', 'normal',
            statement_timestamp() - n * interval '1 second'
          FROM generate_series(1, 10000) n`, scope));
        const path = '/v1/cases?q=synthetic%20large%20inbox&limit=50';
        const token = primary.token;
        const open = async (server = base) => (await request(server, 'GET', path, { token })).body;
        const size = () => databaseQuery(profile, 'owner', async db => (await db.query(`
          SELECT count(*)::integer AS rows, pg_total_relation_size('sf.inbox_snapshot_cases')::integer AS bytes
          FROM sf.inbox_snapshot_cases`)).rows[0]);
        const before = await size();
        const samples = [];
        const cursors = new Set();
        for (let n = 0; n < 20; n++) {
          const time = performance.now();
          const page = await open();
          samples.push(performance.now() - time);
          assert.equal(page.items.length, 50);
          assert.ok(page.nextCursor);
          cursors.add(page.nextCursor);
        }
        const after = await size();
        samples.sort((a, b) => a - b);
        diagnostic.diagnostic(`10,000 cases, 20 opens: rows +${after.rows - before.rows}, retained relation bytes ` +
          `+${after.bytes - before.bytes}, p50=${samples[9].toFixed(1)} ms, p95=${samples[18].toFixed(1)} ms`);
        assert.equal(after.rows - before.rows, 9950);
        assert.equal(cursors.size, 1);

        const first = [...cursors][0];
        const nextPath = path + '&cursor=' + encodeURIComponent(first);
        const continuedAt = performance.now();
        const pageTwo = (await request(base, 'GET', nextPath, { token })).body;
        diagnostic.diagnostic(`Page two returned ${pageTwo.items.length} rows in ${(performance.now() - continuedAt).toFixed(1)} ms`);
        const moved = pageTwo.items[0].id;
        await databaseQuery(profile, 'owner', db => db.query(`
          UPDATE sf.cases c SET site_id = a.site_id, creator_id = a.id
          FROM sf.accounts a WHERE c.id = $1 AND a.username = $2`, [moved, otherSite.username]));
        const expected = await databaseQuery(profile, 'owner', async db => (await db.query(`
          SELECT id FROM sf.cases WHERE id <> $1 AND business_id = $2 AND site_id = $3
            AND subject LIKE 'Synthetic large inbox %' ORDER BY updated_at DESC, id DESC OFFSET 50`,
        [moved, origin.businessId, origin.siteId])).rows.map(row => row.id));
        const actual = [];
        let cursor = first;
        while (cursor) {
          const page = (await request(base, 'GET', path + '&cursor=' + encodeURIComponent(cursor), { token })).body;
          actual.push(...page.items.map(item => item.id));
          assert.notEqual(page.nextCursor, cursor);
          cursor = page.nextCursor;
          assert.ok(actual.length <= 9950);
        }
        assert.equal(expected.length, 9949);
        assert.deepEqual(actual, expected);

        const peerPort = await freePort(0);
        const peerBase = 'http://127.0.0.1:' + peerPort;
        const peer = startApi({ ...profile, apiPort: peerPort });
        try {
          await waitReady(peer, peerBase);
          const concurrent = await Promise.all(Array.from({ length: 6 }, (_, i) => open(i % 2 ? peerBase : base)));
          assert.equal(new Set(concurrent.map(page => page.nextCursor)).size, 1);
          assert.notEqual(concurrent[0].nextCursor, first);
          assert.equal((await size()).rows - after.rows, 9949);
          const snapshot = JSON.parse(Buffer.from(first.split('.')[0], 'base64url')).snapshot;
          await databaseQuery(profile, 'owner', db => db.query(
            "UPDATE sf.inbox_snapshots SET expires_at = now() - interval '1 second' WHERE id = $1", [snapshot],
          ));
          const [firstNode, secondNode] = await Promise.all([open(), open(peerBase)]);
          assert.equal(firstNode.nextCursor, concurrent[0].nextCursor);
          assert.equal(secondNode.nextCursor, firstNode.nextCursor);
          assert.equal((await size()).rows - before.rows, 9949);
          const expired = await request(peerBase, 'GET', nextPath, { token, expected: 400 });
          assert.equal(expired.body.code, 'cursor_expired');
        } finally {
          await stopApi(peer);
        }
      });

      await stopApi(api);
      api = startApi(profile);
      await waitReady(api, base);
      await t.test('inbox retains the original order and membership across changes, restart and revocation', async () => {
        const token = primary.token;
        const seeded = [];
        for (const suffix of ['shelf bracket', 'acrylic stand', 'desk panel', 'display carton']) {
          const created = await request(base, 'POST', '/v1/cases', {
            token, key: randomUUID(), data: { ...input, subject: 'Fixture ' + suffix }, expected: 201,
          });
          seeded.push(created.body.id);
        }
        const path = '/v1/cases?q=fixture&priority=high&status=open&assignment=unassigned&limit=1';
        const lead = await session(base, supervisor);
        const action = (id, data) => request(base, 'POST', '/v1/cases/' + id + '/actions', {
          token: lead.token, key: randomUUID(), data: { expectedCaseRevision: 1, ...data },
        });
        const previouslyExcluded = (await request(base, 'POST', '/v1/cases', {
          token, key: randomUUID(), data: { ...input, subject: 'Fixture container', priority: 'normal' }, expected: 201,
        })).body;
        const fullFirstPage = path.replace('limit=1', 'limit=50');
        const originalPage = (await request(base, 'GET', fullFirstPage, { token })).body;
        const originals = originalPage.items.map(item => item.id);
        assert.deepEqual(new Set(originals), new Set(seeded));
        const firstPage = (await request(base, 'GET', path, { token })).body;
        const ids = [firstPage.items[0].id];
        assert.equal(ids[0], originals[0]);
        await action(originals[1], { action: 'assign', assigneeId: primary.session.id });
        await action(originals[2], { action: 'setPriority', priority: 'urgent' });
        await action(previouslyExcluded.id, { action: 'setPriority', priority: 'high' });
        await request(base, 'POST', '/v1/cases/' + originals[3] + '/messages', {
          token, expected: 201, data: { clientMessageId: randomUUID(), expectedCaseRevision: 1,
            visibility: 'internal', plainText: 'A newer note on a case that still matches the filters' },
        });
        const fresh = (await request(base, 'POST', '/v1/cases', { token, key: randomUUID(),
          data: { ...input, subject: 'Fixture after snapshot' }, expected: 201 })).body;
        const nextPath = cursor => path + '&cursor=' + encodeURIComponent(cursor);
        let cursor = firstPage.nextCursor;
        assert.ok(cursor);
        await request(base, 'GET', nextPath('x' + cursor), { token, expected: 400 });
        const secondLogin = await session(base, second);
        await request(base, 'GET', nextPath(cursor), { token: secondLogin.token, expected: 400 });
        for (const [from, to] of [['priority=high', 'priority=low'], ['q=fixture', 'q=other'],
          ['status=open', 'status=assigned'], ['assignment=unassigned', 'assignment=mine'], ['limit=1', 'limit=2']]) {
          await request(base, 'GET', nextPath(cursor).replace(from, to), { token, expected: 400 });
        }
        const siteLogin = await session(base, otherSite);
        await request(base, 'GET', nextPath(cursor), { token: siteLogin.token, expected: 400 });
        const snapshot = JSON.parse(Buffer.from(cursor.split('.')[0], 'base64url')).snapshot;
        await stopApi(api);
        await stopPostgres(bin, profile);
        await startPostgres(bin, profile);
        api = startApi(profile);
        await waitReady(api, base);
        while (cursor) {
          const next = (await request(base, 'GET', nextPath(cursor), { token })).body;
          for (const item of next.items) {
            if (item.id === originals[1]) assert.equal(item.status, 'assigned');
            if (item.id === originals[2]) assert.equal(item.priority, 'urgent');
            if (item.id === originals[3]) assert.equal(item.revision, 2);
          }
          ids.push(...next.items.map(item => item.id));
          cursor = next.nextCursor;
          assert.ok(ids.length <= originals.length);
        }
        assert.deepEqual(ids, originals);
        assert.ok(!ids.includes(fresh.id));
        await databaseQuery(profile, 'owner', db => db.query(
          "UPDATE sf.inbox_snapshots SET expires_at = now() - interval '1 second' WHERE id = $1", [snapshot],
        ));
        const expired = await request(base, 'GET', nextPath(firstPage.nextCursor), { token, expected: 400 });
        assert.equal(expired.body.code, 'cursor_expired');
        const refreshed = (await request(base, 'GET', fullFirstPage, { token })).body;
        assert.deepEqual(new Set(refreshed.items.map(item => item.id)),
          new Set([fresh.id, previouslyExcluded.id, originals[0], originals[3]]));
        const purged = await databaseQuery(profile, 'owner', db => db.query(
          'SELECT 1 FROM sf.inbox_snapshot_cases WHERE snapshot_id = $1', [snapshot],
        ));
        assert.equal(purged.rowCount, 0);

        await request(base, 'DELETE', '/v1/session', { token: secondLogin.token, expected: 204 });
        await request(base, 'GET', '/v1/session', { token: secondLogin.token, expected: 401 });
        const current = await session(base, second);
        const updated = { ...second, password: hex() };
        setup(profile, 'recover', { owner, agent: updated });
        await request(base, 'GET', '/v1/session', { token: current.token, expected: 401 });
        await session(base, second, 401);
        const recovered = await session(base, updated);
        const beforeRevocation = (await request(base, 'GET', path, { token: recovered.token })).body.nextCursor;
        assert.ok(beforeRevocation);
        setup(profile, 'revoke', { owner, agent: { username: second.username } });
        await request(base, 'GET', nextPath(beforeRevocation), { token: recovered.token, expected: 401 });
        await request(base, 'GET', '/v1/cases/' + receipt.id, { token: recovered.token, expected: 401 });

        await databaseQuery(profile, 'owner', async db => {
          const result = await db.query("UPDATE sf.sessions SET expires_at = created_at + interval '0.001 seconds' " +
            'WHERE account_id = $1', [primary.session.id]);
          assert.equal(result.rowCount, 1);
        });
        await request(base, 'POST', '/v1/cases',
          { token, key: firstOperation, data: input, expected: 401 });
      });

      await t.test('restores an encrypted engine-consistent backup into a new empty database', async diagnostic => {
        const backup = fileURLToPath(new URL('../../.runtime/' + name + '/verified.dump.gcm', import.meta.url));
        const common = ['-h', '127.0.0.1', '-p', String(profile.pgPort), '-U', 'supportflow_owner'];
        const env = { ...process.env, PGPASSWORD: profile.owner };
        const inventory = db => databaseQuery(profile, 'owner', async client => {
          const rows = [];
          for (const table of ['cases', 'case_events', 'case_messages', 'case_receipts', 'case_work_receipts']) {
            const result = await client.query(`
              SELECT count(*)::int AS count, md5(string_agg(row_data, '' ORDER BY row_data)) AS digest
              FROM (SELECT to_jsonb(entry)::text AS row_data FROM sf.${table} entry) source`);
            rows.push(result.rows[0]);
          }
          return rows;
        }, db);
        const expected = await inventory(name);
        const started = performance.now();
        const dump = runPg(bin, 'pg_dump', [...common, '-Fc', name], { env, encoding: 'buffer', maxBuffer: 64 << 20 });
        const key = randomBytes(32);
        const nonce = randomBytes(12);
        const cipher = createCipheriv('aes-256-gcm', key, nonce);
        const encrypted = Buffer.concat([cipher.update(dump), cipher.final()]);
        await writeFile(backup, Buffer.concat([nonce, cipher.getAuthTag(), encrypted]), { flag: 'wx', mode: 0o600 });
        const backupMs = performance.now() - started;
        const restoreStarted = performance.now();
        const archived = await readFile(backup);
        const decipher = createDecipheriv('aes-256-gcm', key, archived.subarray(0, 12));
        decipher.setAuthTag(archived.subarray(12, 28));
        const restoredDump = Buffer.concat([decipher.update(archived.subarray(28)), decipher.final()]);
        const restored = 'supportflow_restore_' + randomUUID().slice(0, 8);
        await databaseQuery(profile, 'admin', async db => {
          await db.query('CREATE DATABASE ' + restored + ' OWNER supportflow_owner');
          await db.query('REVOKE ALL ON DATABASE ' + restored + ' FROM PUBLIC');
          await db.query('GRANT CONNECT ON DATABASE ' + restored + ' TO supportflow_api');
        }, 'postgres');
        runPg(bin, 'pg_restore', [...common, '--exit-on-error', '-d', restored], { env, input: restoredDump });
        assert.deepEqual(await inventory(restored), expected);
        await stopApi(api);
        api = startApi(profile, restored);
        await waitReady(api, base);
        const login = await session(base, first);
        const result = (await request(base, 'GET', '/v1/cases/' + receipt.id, { token: login.token })).body;
        assert.deepEqual(result.item, receipt);
        assert.equal(result.events.length, 1);
        diagnostic.diagnostic(`Encrypted ${archived.length} bytes in ${Math.round(backupMs)} ms. Restored and verified ` +
          `${expected.map(row => row.count).join('/')} records in ${Math.round(performance.now() - restoreStarted)} ms.`);
      });

      await t.test('forwards an existing version 1 case, event and receipt without changing their IDs', async legacyTest => {
        const upgrade = 'supportflow_test_' + randomUUID().slice(0, 8);
        await databaseQuery(profile, 'admin', async db => {
          await db.query('CREATE DATABASE ' + upgrade + ' OWNER supportflow_owner');
          await db.query('GRANT CONNECT ON DATABASE ' + upgrade + ' TO supportflow_api');
        }, 'postgres');
        assert.deepEqual(setup(profile, 'migrate', undefined, 0, { target: '1', db: upgrade }), { version: 1 });
        const legacy = setup(profile, 'bootstrap', { owner, business: 'Legacy synthetic desk', site: 'Desk' },
          0, { db: upgrade });
        const agent = setup(profile, 'enroll', { owner, agent: first }, 0, { db: upgrade });
        const id = randomUUID();
        const key = randomUUID();
        await databaseQuery(profile, 'owner', async db => {
          const scope = [legacy.businessId, legacy.siteId, id, agent.id];
          await db.query('INSERT INTO sf.cases (business_id, site_id, id, creator_id, subject, category, priority) ' +
            "VALUES ($1, $2, $3, $4, 'Older synthetic intake', 'other', 'normal')", scope);
          await db.query('INSERT INTO sf.case_events (business_id, site_id, case_id, actor_id, revision, kind) ' +
            "VALUES ($1, $2, $3, $4, 1, 'created')", scope);
          await db.query('INSERT INTO sf.case_receipts (business_id, site_id, case_id, actor_id, operation_id,' +
            " fingerprint, response) VALUES ($1, $2, $3, $4, $5, 'legacy', $6)", [...scope, key, { id }]);
        }, upgrade);
        assert.deepEqual(setup(profile, 'migrate', undefined, 0, { target: '2', db: upgrade }), { version: 2 });
        const legacyMessage = {
          clientMessageId: randomUUID(), visibility: 'public', plainText: 'Original P1 reply', expectedCaseRevision: 1,
        };
        const messageId = randomUUID();
        const committedAt = '2026-11-26T18:00:00.000Z';
        const legacyReceipt = { messageId, sequence: 1, visibility: 'public', committedAt, caseRevision: 2 };
        await databaseQuery(profile, 'owner', async db => {
          const scope = [legacy.businessId, legacy.siteId, id, agent.id];
          await db.query('INSERT INTO sf.case_messages (business_id, site_id, case_id, sender_id, id, sequence,' +
            " public_sequence, visibility, plain_text, committed_at) VALUES ($1,$2,$3,$4,$5,1,1,'public',$6,$7)",
          [...scope, messageId, legacyMessage.plainText, committedAt]);
          await db.query('UPDATE sf.cases SET revision=2, message_sequence=1, public_sequence=1 WHERE id=$1', [id]);
          await db.query('INSERT INTO sf.case_events (business_id, site_id, case_id, actor_id, revision, kind) ' +
            "VALUES ($1, $2, $3, $4, 2, 'messageAdded')", scope);
          await db.query('INSERT INTO sf.case_work_receipts (business_id, site_id, case_id, actor_id, operation_id,' +
            ' fingerprint, response) VALUES ($1,$2,$3,$4,$5,$6,$7)',
          [...scope, legacyMessage.clientMessageId, digest(JSON.stringify(['message', legacyMessage])), legacyReceipt]);
        }, upgrade);
        assert.deepEqual(setup(profile, 'migrate', undefined, 0, { target: '3', db: upgrade }), { version: 3 });
        assert.deepEqual(setup(profile, 'migrate', undefined, 0, { target: '4', db: upgrade }), { version: 4 });
        const snapshot = randomUUID();
        await databaseQuery(profile, 'owner', async db => {
          await db.query(`INSERT INTO sf.inbox_snapshots (id, business_id, site_id, actor_id, expires_at)
            VALUES ($1, $2, $3, $4, now() + interval '15 minutes')`, [snapshot, legacy.businessId, legacy.siteId, agent.id]);
          await db.query('INSERT INTO sf.inbox_snapshot_cases VALUES ($1, 2, $2)', [snapshot, id]);
        }, upgrade);
        const legacyCursor = encodeCursor(profile.cursor,
          ['inbox-snapshot', legacy.businessId, legacy.siteId, agent.id, '', '', undefined, undefined, 1],
          { snapshot, position: 1 });
        assert.deepEqual(setup(profile, 'migrate', undefined, 0, { target: '5', db: upgrade }), { version: 5 });
        assert.deepEqual(setup(profile, 'migrate', undefined, 0, { db: upgrade }), { version: 6 });
        await stopApi(api);
        api = startApi(profile, upgrade);
        await waitReady(api, base);
        const login = await session(base, first);
        const path = '/v1/cases/' + id;
        const continued = await request(base, 'GET', '/v1/cases?limit=1&cursor=' + encodeURIComponent(legacyCursor),
          { token: login.token });
        assert.deepEqual(continued.body.items.map(item => item.id), [id]);
        assert.equal(continued.body.nextCursor, null);
        const detail = await request(base, 'GET', path, { token: login.token });
        assert.equal(detail.body.item.id, id);
        assert.equal(detail.body.item.assigneeId, null);
        assert.deepEqual(detail.body.events.map(event => event.kind), ['created', 'messageAdded']);
        const row = await databaseQuery(profile, 'api',
          db => db.query('SELECT response FROM sf.case_receipts WHERE operation_id = $1', [key]), upgrade);
        assert.deepEqual(row.rows, [{ response: { id } }]);
        assert.deepEqual((await request(base, 'POST', path + '/messages', {
          token: login.token, data: legacyMessage,
        })).body, legacyReceipt);
        await databaseQuery(profile, 'api', async db => {
          await assert.rejects(db.query("UPDATE sf.case_messages SET plain_text='rewrite' WHERE id=$1", [messageId]),
            { code: '42501' });
          const scope = [legacy.businessId, legacy.siteId, id, agent.id];
          await assert.rejects(db.query('INSERT INTO sf.case_messages (business_id, site_id, case_id, sender_id, id,' +
            " sequence, visibility, plain_text, corrects_message_id) VALUES ($1,$2,$3,$4,$5,2,'internal','Mismatch',$6)",
          [...scope, randomUUID(), messageId]), { code: '23503' });
        }, upgrade);
        const claim = await request(base, 'POST', path + '/actions', { token: login.token, key: randomUUID(),
          data: { action: 'claim', expectedCaseRevision: 2 } });
        assert.equal(claim.body.revision, 3);
        await checkWorkforce({ t: legacyTest, profile, port: await freePort(0), url: dbUrl(profile, 'api', upgrade),
          stopApi, agent, historical: { id, message: legacyMessage, receipt: legacyReceipt },
          dbQuery: (role, callback) => databaseQuery(profile, role, callback, upgrade),
          setup: (command, reference, env, failure) => {
            const result = setup(profile, command, { owner, ...reference }, failure ? 1 : 0, { db: upgrade, env });
            assert.deepEqual(result, failure ?? { id: agent.id });
          },
        });
      });
    } finally {
      await stopApi(api);
      await stopPostgres(bin, profile);
    }
  });
