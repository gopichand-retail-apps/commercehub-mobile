import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { dropResponse } from './work-checks.mjs';

async function create(request, base, token, subject) {
  return (await request(base, 'POST', '/v1/cases', {
    token, key: randomUUID(), expected: 201,
    data: { subject, category: 'other', priority: 'normal' },
  })).body;
}

export async function checkLargeRoster({ base, request, site, agent, lead, ownerQuery, otherSiteUsername }) {
  const roster = '/v1/site/agents?q=review.staff';
  const page = async (path = roster, expected = 200) =>
    (await request(base, 'GET', path, { token: lead.token, expected })).body;
  const enableThrough = n => ownerQuery(db => db.query(
    "UPDATE sf.accounts SET enabled = (username <= $1) WHERE username LIKE 'review.staff-%' AND site_id = $2",
    ['review.staff-' + String(n).padStart(3, '0'), site.siteId],
  ));
  await ownerQuery(db => db.query(`
    INSERT INTO sf.accounts (id, username, password_hash, business_id, site_id, role, enabled)
    SELECT gen_random_uuid(), 'review.staff-' || lpad(n::text, 3, '0'), a.password_hash, a.business_id, a.site_id,
      'agent', true FROM generate_series(1, 68) n CROSS JOIN sf.accounts a WHERE a.id = $1`, [agent.session.id]));
  await ownerQuery(db => db.query(`
    INSERT INTO sf.accounts (id, username, password_hash, business_id, site_id, role, enabled)
    SELECT gen_random_uuid(), 'review.staff-other-site', password_hash, business_id, site_id, 'agent', true
    FROM sf.accounts WHERE username = $1`, [otherSiteUsername]));

  for (const count of [0, 1, 50, 51, 68]) {
    await enableThrough(count);
    const first = await page();
    assert.equal(first.items.length, Math.min(count, 50));
    assert.equal(first.nextCursor !== null, count > 50);
    if (count <= 50) continue;
    const next = await page(roster + '&cursor=' + encodeURIComponent(first.nextCursor));
    const expected = Array.from({ length: count }, (_, i) => 'review.staff-' + String(i + 1).padStart(3, '0'));
    assert.deepEqual([...first.items, ...next.items].map(item => item.username), expected);
    assert.equal(next.nextCursor, null);
  }
  const first = await page();
  await page(roster + '&q=duplicate', 400);
  await page('/v1/site/agents?q=' + 'a'.repeat(41), 400);
  await page('/v1/site/agents?q=different&cursor=' + encodeURIComponent(first.nextCursor), 400);
  const found = await page('/v1/site/agents?q=REVIEW.STAFF-068');
  assert.equal(found.items.length, 1);
  const assignee = found.items[0];
  const { id } = await create(request, base, agent.token, 'Large roster assignment check');
  const actionPath = '/v1/cases/' + id + '/actions';
  const assignment = { action: 'assign', assigneeId: assignee.id, expectedCaseRevision: 1 };
  await enableThrough(67);
  await request(base, 'POST', actionPath, { token: lead.token, key: randomUUID(), data: assignment, expected: 422 });
  await enableThrough(68);
  const key = randomUUID();
  await dropResponse(base, actionPath, lead.token, assignment, { key, status: 200 });
  const replay = await request(base, 'POST', actionPath, { token: lead.token, key, data: assignment });
  assert.equal(replay.body.revision, 2);
  assert.equal(replay.body.assigneeName, assignee.username);
  const detail = await request(base, 'GET', '/v1/cases/' + id, { token: lead.token });
  const stale = await request(base, 'POST', actionPath, { token: lead.token, key: randomUUID(),
    data: { ...assignment, assigneeId: first.items[0].id }, expected: 409 });
  assert.equal(stale.body.code, 'stale_revision');
  assert.deepEqual(detail.body.events.map(event => event.kind), ['created', 'assigned']);
  assert.equal(detail.body.events[1].details.after.assigneeId, assignee.id);
}

export async function checkLongThread({ base, request, site, agent, ownerQuery }) {
  const { id } = await create(request, base, agent.token, 'Long transcript review check');
  const scope = [site.businessId, site.siteId, id, agent.session.id];
  const original = randomUUID();
  await ownerQuery(async db => {
    await db.query(`
      INSERT INTO sf.case_messages
        (business_id, site_id, case_id, sender_id, id, sequence, public_sequence, visibility, plain_text)
      SELECT $1, $2, $3, $4, CASE WHEN n=1 THEN $5 ELSE gen_random_uuid() END, n,
        CASE WHEN n % 2 = 0 THEN n / 2 END, CASE WHEN n % 2 = 0 THEN 'public' ELSE 'internal' END, 'Entry ' || n
      FROM generate_series(1, 150) n`, [...scope, original]);
    await db.query(`
      INSERT INTO sf.case_events (business_id, site_id, case_id, actor_id, revision, kind, details)
      SELECT business_id, site_id, case_id, sender_id, sequence + 1, 'messageAdded',
        jsonb_build_object('messageId', id, 'visibility', visibility)
      FROM sf.case_messages WHERE case_id = $1`, [id]);
    await db.query('UPDATE sf.cases SET message_sequence = 150, public_sequence = 75, revision = 151 WHERE id = $1', [id]);
  });
  const path = '/v1/cases/' + id + '/messages';
  const token = agent.token;
  const append = async data => (await request(base, 'POST', path, { token, data, expected: 201 })).body;
  const read = async query => (await request(base, 'GET', path + '?' + query, { token })).body;
  const correction = await append({ clientMessageId: randomUUID(), expectedCaseRevision: 151,
    visibility: 'internal', plainText: 'Correction to the original', correctsMessageId: original });
  const latest = await read('latest=true');
  assert.equal(latest.items.at(-1).id, correction.messageId);
  assert.equal(latest.items.at(-1).correctsSequence, 1);
  assert.equal(latest.hasMore, false);
  let page = latest;
  const backwards = page.items.map(item => item.sequence);
  while (page.previousCursor) {
    page = await read('before=' + encodeURIComponent(page.previousCursor));
    backwards.unshift(...page.items.map(item => item.sequence));
  }
  assert.equal(page.items[0].id, original);
  const expected = Array.from({ length: 151 }, (_, index) => index + 1);
  assert.deepEqual(backwards, expected);
  const forwards = page.items.map(item => item.sequence);
  while (page.hasMore) {
    page = await read('after=' + encodeURIComponent(page.nextCursor));
    forwards.push(...page.items.map(item => item.sequence));
  }
  assert.deepEqual(forwards, expected);
  await append({ clientMessageId: randomUUID(), expectedCaseRevision: 152,
    visibility: 'public', plainText: 'New public follow-up' });
  const newPage = await read('after=' + encodeURIComponent(page.nextCursor));
  assert.deepEqual(newPage.items.map(item => item.sequence), [152]);
  const publicRows = await ownerQuery(async db => (await db.query(`
    SELECT public_sequence, plain_text, corrects_message_id FROM sf.case_public_thread
    WHERE case_id = $1 ORDER BY public_sequence`, [id])).rows);
  assert.deepEqual(publicRows.map(item => item.public_sequence), Array.from({ length: 76 }, (_, i) => i + 1));
  assert.ok(publicRows.every(item => item.corrects_message_id === null));
  assert.deepEqual(publicRows.map(item => item.plain_text),
    [...Array.from({ length: 75 }, (_, index) => 'Entry ' + (index + 1) * 2), 'New public follow-up']);
}
