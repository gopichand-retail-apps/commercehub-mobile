import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { hashPassword } from '../src/identity.ts';
import { dropResponse } from './work-checks.mjs';

const publicColumns = ['business_id', 'case_id', 'committed_at', 'corrects_message_id', 'id', 'plain_text',
  'public_sequence', 'site_id'];

export async function checkHandover({ test, base, request, site, agent, lead, ownerQuery, apiQuery }) {
  const create = async subject => (await request(base, 'POST', '/v1/cases', { token: agent.token, key: randomUUID(),
    expected: 201, data: { subject, category: 'other', priority: 'normal' } })).body;
  const counts = id => ownerQuery(async db => {
    const one = async sql => Number((await db.query(sql, [id])).rows[0].n);
    return {
      messages: await one('SELECT count(*) n FROM sf.case_messages WHERE case_id = $1'),
      events: await one("SELECT count(*) n FROM sf.case_events WHERE case_id = $1 AND kind = 'messageAdded'"),
      receipts: await one('SELECT count(*) n FROM sf.case_work_receipts WHERE case_id = $1'),
    };
  });

  await test('a public reply and an internal note reach staff readers once and the customer projection only for the reply',
    async () => {
      const item = await create('Handover exactly-once case');
      const path = '/v1/cases/' + item.id + '/messages';
      const reply = { clientMessageId: randomUUID(), expectedCaseRevision: 1, visibility: 'public',
        plainText: 'We will replace the carton' };
      const pair = await Promise.all([1, 2].map(() => request(base, 'POST', path,
        { token: agent.token, data: reply, expected: null })));
      assert.deepEqual(pair.map(r => r.status).sort(), [200, 201]);
      await dropResponse(base, path, agent.token, reply, { status: 200 });
      assert.deepEqual(await counts(item.id), { messages: 1, events: 1, receipts: 1 });
      await request(base, 'POST', path, { token: agent.token, expected: 201, data: { clientMessageId: randomUUID(),
        expectedCaseRevision: 2, visibility: 'internal', plainText: 'Customer is a repeat caller' } });
      const staff = (await request(base, 'GET', path, { token: lead.token })).body.items;
      assert.deepEqual(staff.map(m => m.visibility), ['public', 'internal']);
      const history = (await request(base, 'GET', '/v1/cases/' + item.id, { token: lead.token })).body.events;
      assert.deepEqual(history.map(e => e.kind), ['created', 'messageAdded', 'messageAdded']);
      const projected = await apiQuery(async db => (await db.query(
        'SELECT plain_text FROM sf.case_public_thread WHERE case_id = $1', [item.id])).rows);
      assert.deepEqual(projected, [{ plain_text: 'We will replace the carton' }]);
    });

  await test('the customer projection is an explicit allowlist and the stored contract records no delivery', async () => {
    await ownerQuery(async db => {
      const columns = async (table, schema = 'sf') => (await db.query(
        'SELECT column_name FROM information_schema.columns WHERE table_schema = $1 AND table_name = $2 ' +
          'ORDER BY column_name', [schema, table])).rows.map(r => r.column_name);
      assert.deepEqual(await columns('case_public_thread'), publicColumns);
      const stored = await columns('case_messages');
      assert.ok(!stored.some(name => /deliver|sent|email|notif|portal/.test(name)), stored.join());
      const open = await db.query("SELECT has_table_privilege('public', 'sf.case_public_thread', 'SELECT') AS ok");
      assert.equal(open.rows[0].ok, false);
      const rule = await db.query("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " +
        "WHERE conname = 'case_messages_check' AND conrelid = 'sf.case_messages'::regclass");
      assert.match(rule.rows[0]?.def ?? '', /visibility.*public.*public_sequence IS NOT NULL/);
    });
  });

  await test('a site change while a thread is open denies its text, history and further entries', async () => {
    const item = await create('Handover revoked site case');
    const secret = 'Internal note that must vanish';
    await request(base, 'POST', '/v1/cases/' + item.id + '/messages', { token: agent.token, expected: 201,
      data: { clientMessageId: randomUUID(), expectedCaseRevision: 1, visibility: 'internal', plainText: secret } });
    const login = { username: 'synthetic.mover', password: randomUUID() + randomUUID() };
    const id = randomUUID();
    const other = randomUUID();
    await ownerQuery(async db => {
      await db.query("INSERT INTO sf.sites VALUES ($1, $2, 'Moved site')", [site.businessId, other]);
      await db.query("INSERT INTO sf.accounts VALUES ($1, $2, $3, $4, $5, 'agent', true)",
        [id, login.username, await hashPassword(login.password), site.businessId, site.siteId]);
    });
    const mover = (await request(base, 'POST', '/v1/session', { data: login, expected: 201 })).body;
    const path = '/v1/cases/' + item.id;
    assert.ok(JSON.stringify((await request(base, 'GET', path + '/messages', { token: mover.token })).body)
      .includes(secret));
    await ownerQuery(db => db.query('UPDATE sf.accounts SET site_id = $2 WHERE id = $1', [id, other]));
    const write = { clientMessageId: randomUUID(), expectedCaseRevision: 2, visibility: 'internal', plainText: 'late' };
    for (const [method, suffix, data] of [['GET', '/messages'], ['GET', ''], ['GET', '/history?before=x'],
      ['POST', '/messages', write]]) {
      const denied = await request(base, method, path + suffix,
        { token: mover.token, data, expected: 404 });
      assert.ok(!JSON.stringify(denied.body).includes(secret));
    }
    assert.equal((await counts(item.id)).messages, 1);
  });

  await test('opening another filter leaves an open snapshot untouched and its cursor continues the original order',
    async () => {
      const tag = 'Filterorder ' + randomUUID().slice(0, 6);
      const made = [];
      for (const n of [1, 2, 3, 4]) made.push((await create(tag + ' ' + n)).id);
      const q = '/v1/cases?q=' + encodeURIComponent(tag) + '&assignment=unassigned&limit=2';
      const first = (await request(base, 'GET', q, { token: agent.token })).body;
      const snapshot = JSON.parse(Buffer.from(first.nextCursor.split('.')[0], 'base64url')).snapshot;
      const rows = () => ownerQuery(async db => (await db.query(
        'SELECT position, case_id FROM sf.inbox_snapshot_cases WHERE snapshot_id = $1 ORDER BY position',
        [snapshot])).rows);
      const before = await rows();
      assert.equal(before.length, 2);
      // Reprioritize a case the agent has already seen, then open a different filter that matches it.
      const seen = first.items[0].id;
      await request(base, 'POST', '/v1/cases/' + seen + '/actions', { token: lead.token, key: randomUUID(),
        data: { action: 'setPriority', expectedCaseRevision: 1, priority: 'urgent' } });
      const other = (await request(base, 'GET', '/v1/cases?q=' + encodeURIComponent(tag) + '&priority=urgent',
        { token: agent.token })).body;
      assert.deepEqual(other.items.map(i => i.id), [seen]);
      assert.deepEqual(await rows(), before);
      const rest = (await request(base, 'GET', q + '&cursor=' + encodeURIComponent(first.nextCursor),
        { token: agent.token })).body;
      const all = [...first.items, ...rest.items].map(i => i.id);
      assert.equal(new Set(all).size, 4);
      assert.deepEqual(new Set(all), new Set(made));
      assert.equal(rest.items.find(i => i.id === seen), undefined);
    });
}
