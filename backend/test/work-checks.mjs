import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { request as httpRequest } from 'node:http';
import { setTimeout as delay } from 'node:timers/promises';

export function dropResponse(base, path, token, data, { key, status = 201 } = {}) {
  return new Promise((resolve, reject) => {
    const body = JSON.stringify(data);
    const request = httpRequest(base + path, {
      method: 'POST',
      headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json',
        'content-length': Buffer.byteLength(body), ...(key && { 'idempotency-key': key }) },
      timeout: 3000,
    }, response => {
      // HTTP status starts after the transaction has committed. The body is never consumed.
      response.destroy();
      response.statusCode === status ? resolve() : reject(new Error('Expected a committed command'));
    });
    request.on('timeout', () => request.destroy(new Error('Request timed out')));
    request.on('error', reject);
    request.end(body);
  });
}

export async function checkCaseWork({ test, base, request, agent, peer, supervisor, outsider, project }) {
  const intake = await request(base, 'POST', '/v1/cases', { token: agent.token, key: randomUUID(), expected: 201,
    data: { subject: 'Synthetic service escalation', category: 'account', priority: 'normal' } });
  const path = '/v1/cases/' + intake.body.id;
  const action = (account, data, expected = 200, key = randomUUID()) =>
    request(base, 'POST', path + '/actions', { token: account.token, key, data, expected });
  const thread = (account, args = '', expected = 200) =>
    request(base, 'GET', path + '/messages' + args, { token: account.token, expected });
  const note = (account, data, expected) =>
    request(base, 'POST', path + '/messages', { token: account.token, data, expected });

  await test('case revisions enforce role, assignment and supervisor transitions', async () => {
    await request(base, 'GET', '/v1/site/agents', { token: agent.token, expected: 403 });
    const directory = await request(base, 'GET', '/v1/site/agents', { token: supervisor.token });
    assert.ok(!directory.body.items.some(item => item.id === outsider.session.id));
    for (const account of [agent, peer, supervisor]) assert.ok(directory.body.items.some(i => i.id === account.session.id));
    await action(agent, { action: 'assign', assigneeId: peer.session.id, expectedCaseRevision: 1 }, 403);
    await action(supervisor, { action: 'assign', assigneeId: outsider.session.id, expectedCaseRevision: 1 }, 422);
    await action(outsider, { action: 'claim', expectedCaseRevision: 1 }, 404);
    const racers = await Promise.all([agent, peer].map(account =>
      action(account, { action: 'claim', expectedCaseRevision: 1 }, null)));
    assert.deepEqual(racers.map(reply => reply.status).sort(), [200, 409]);
    assert.equal(racers.find(reply => reply.status === 409)?.body.code, 'stale_revision');
    const claim = racers.find(reply => reply.status === 200).body;
    const assigned = claim.assigneeId === agent.session.id ? agent : peer;
    const waiting = assigned === agent ? peer : agent;
    assert.equal(claim.revision, 2);
    assert.equal(claim.assigneeName, assigned.session.username);
    await action(waiting, { action: 'claim', expectedCaseRevision: 2 }, 409);
    await action(waiting, { action: 'setPriority', expectedCaseRevision: 2, priority: 'urgent' }, 403);
    await action(supervisor, { action: 'assign', assigneeId: assigned.session.id, expectedCaseRevision: 2 }, 409);
    await action(waiting, { action: 'start', expectedCaseRevision: 2 }, 403);
    const key = randomUUID();
    const reassignment = { action: 'assign', assigneeId: waiting.session.id, expectedCaseRevision: 2 };
    const next = await action(supervisor, reassignment, 200, key);
    assert.equal(next.body.revision, 3);
    assert.deepEqual((await action(supervisor, reassignment, 200, key)).body, next.body);
    await action(supervisor, { ...reassignment, assigneeId: supervisor.session.id }, 409, key);
    const mine = await request(base, 'GET', '/v1/cases?status=assigned&assignment=mine', { token: waiting.token });
    assert.deepEqual(mine.body.items.map(item => item.id), [intake.body.id]);
    await action(waiting, { action: 'start', expectedCaseRevision: 3 });
    await action(waiting, { action: 'resolve', expectedCaseRevision: 4, outcome: 'solved', reason: 'short' }, 422);
    await action(assigned, { action: 'resolve', expectedCaseRevision: 4, outcome: 'solved', reason: 'Fixed the issue' }, 403);
    const resolved = await action(supervisor, { action: 'resolve', expectedCaseRevision: 4,
      outcome: 'workaround', reason: 'Provided a verified workaround' });
    assert.equal(resolved.body.status, 'resolved');
    await note(waiting, { clientMessageId: randomUUID(), expectedCaseRevision: 5,
      visibility: 'internal', plainText: 'Wait until the issue is reopened' }, 409);
    await action(supervisor, { action: 'assign', assigneeId: assigned.session.id, expectedCaseRevision: 5 }, 409);
    await action(waiting, { action: 'reopen', expectedCaseRevision: 5, reason: 'Still happening' }, 403);
    await action(supervisor, { action: 'reopen', expectedCaseRevision: 5, reason: 'The issue returned' });
    const prioritized = await action(supervisor, { action: 'setPriority', expectedCaseRevision: 6, priority: 'urgent' });
    assert.equal(prioritized.body.status, 'open');
    assert.equal(prioritized.body.assigneeId, null);
    assert.equal(prioritized.body.priority, 'urgent');
    await action(supervisor, { action: 'setPriority', expectedCaseRevision: 7, priority: 'urgent' }, 409);
    await action(supervisor, { action: 'reopen', expectedCaseRevision: 7, reason: 'The issue returned' }, 409);
    const history = await request(base, 'GET', path, { token: agent.token });
    assert.deepEqual(history.body.events.map(event => event.kind),
      ['created', 'claimed', 'assigned', 'started', 'resolved', 'reopened', 'prioritized']);
    assert.equal(history.body.events[2].details.before.assigneeId, assigned.session.id);
    assert.equal(history.body.events[2].details.after.assigneeId, waiting.session.id);
    assert.equal(history.body.events[4].details.outcome, 'workaround');
    assert.equal(history.body.events[5].details.reason, 'The issue returned');
  });

  await test('lost message acknowledgement, cursor replay and private projection survive reconciliation', async () => {
    const baseline = await thread(peer, '?limit=1');
    assert.deepEqual(baseline.body.items, []);
    const privateData = { clientMessageId: randomUUID(), expectedCaseRevision: 7, visibility: 'internal',
      plainText: 'Internal synthetic troubleshooting' };
    await note(agent, { ...privateData, visibility: 'invalid' }, 422);
    await note(agent, { ...privateData, plainText: ' ' }, 422);
    await note(outsider, privateData, 404);
    await thread(outsider, '', 404);

    await dropResponse(base, path + '/messages', agent.token, privateData);
    const replay = await note(agent, privateData, 200);
    assert.equal(replay.body.sequence, 1);
    assert.equal(replay.body.caseRevision, 8);
    const projected = await project(intake.body.id);
    assert.deepEqual(projected, []);
    await note(agent, { ...privateData, visibility: 'public' }, 409);
    await note(agent, { ...privateData, clientMessageId: randomUUID() }, 409);

    const started = performance.now();
    const published = await note(agent, {
      ...privateData, clientMessageId: randomUUID(), expectedCaseRevision: 8, visibility: 'public',
      plainText: 'Public synthetic update',
    }, 201);
    const cursorArg = cursor => '&after=' + encodeURIComponent(cursor);
    await delay(100);
    const privatePage = await thread(peer, '?limit=1' + cursorArg(baseline.body.nextCursor));
    const publicPage = await thread(peer, '?limit=1' + cursorArg(privatePage.body.nextCursor));
    assert.deepEqual(privatePage.body.items.map(item => item.id), [replay.body.messageId]);
    assert.deepEqual(publicPage.body.items.map(item => item.id), [published.body.messageId]);
    assert.strictEqual(privatePage.body.hasMore, true);
    assert.strictEqual(publicPage.body.hasMore, false);
    assert.equal(publicPage.body.items[0].senderName, agent.session.username);
    assert.equal(publicPage.body.caseRevision, 9);
    assert.deepEqual(await project(intake.body.id), [{ id: published.body.messageId, position: 1,
      plain_text: 'Public synthetic update', corrects_message_id: null }]);
    await thread(agent, '?limit=1' + cursorArg(publicPage.body.nextCursor), 400);
    await thread(peer, '?limit=100', 400);
    const caughtUp = await thread(peer, '?limit=1' + cursorArg(publicPage.body.nextCursor));
    assert.deepEqual(caughtUp.body.items, []);
    assert.equal(caughtUp.body.nextCursor, publicPage.body.nextCursor);
    assert.ok(performance.now() - started <= 6500, 'Local peer read exceeded the thread interval plus request allowance');
  });

  await test('corrections retain original content, scope and audience through replay', async () => {
    const original = (await thread(agent)).body.items;
    const [internal, published] = original;
    const correction = {
      clientMessageId: randomUUID(), expectedCaseRevision: 9, visibility: 'internal',
      plainText: 'Corrected the internal troubleshooting sequence', correctsMessageId: internal.id,
    };
    for (const correctsMessageId of [randomUUID(), 'invalid']) {
      const denied = await note(agent, { ...correction, correctsMessageId }, 422);
      assert.equal(denied.body.code, 'invalid_correction');
    }
    await note(outsider, correction, 404);
    const wrongAuthor = await note(peer, correction, 403);
    assert.equal(wrongAuthor.body.code, 'correction_author_required');
    const wrongAudience = await note(agent, { ...correction, visibility: 'public' }, 422);
    assert.equal(wrongAudience.body.code, 'invalid_correction');

    const secondCase = await request(base, 'POST', '/v1/cases', { token: agent.token, key: randomUUID(),
      data: { subject: 'Other synthetic correction case', category: 'account', priority: 'normal' }, expected: 201 });
    await request(base, 'POST', '/v1/cases/' + secondCase.body.id + '/messages', {
      token: agent.token, data: { ...correction, expectedCaseRevision: 1 }, expected: 422,
    });

    const privateFix = (await note(agent, correction, 201)).body;
    assert.equal(privateFix.correctsMessageId, internal.id);
    assert.deepEqual((await note(agent, correction, 200)).body, privateFix);
    await note(agent, { ...correction, correctsMessageId: published.id }, 409);
    assert.deepEqual(await project(intake.body.id), [{ id: published.id, position: 1,
      plain_text: published.plainText, corrects_message_id: null }]);

    const publicFix = (await note(supervisor, { ...correction, expectedCaseRevision: 10, clientMessageId: randomUUID(),
      visibility: 'public', correctsMessageId: published.id, plainText: 'Corrected public update' }, 201)).body;
    const entries = (await thread(peer)).body.items;
    assert.equal(entries.length, 4);
    assert.deepEqual(entries.slice(0, 2), original);
    assert.deepEqual(entries.slice(2).map(entry => [entry.correctsSequence, entry.correctsMessageId]),
      [[1, internal.id], [2, published.id]]);
    const projection = await project(intake.body.id);
    assert.deepEqual(projection.map(row => [row.id, row.position, row.corrects_message_id]),
      [[published.id, 1, null], [publicFix.messageId, 2, published.id]]);
    assert.ok(!JSON.stringify(projection).includes(internal.id));
    const detail = await request(base, 'GET', path, { token: agent.token });
    assert.deepEqual(detail.body.events.at(-1).details, {
      messageId: publicFix.messageId, visibility: 'public', correctsMessageId: published.id,
    });
  });

  await test('staff history pages all 55 revisions back to intake with private correction links', async () => {
    const created = await request(base, 'POST', '/v1/cases', { token: agent.token, key: randomUUID(), expected: 201,
      data: { subject: 'Synthetic long case history', category: 'other', priority: 'normal' } });
    const detailPath = '/v1/cases/' + created.body.id;
    const send = (revision, visibility, extra = {}, expected = 201) => request(base, 'POST', detailPath + '/messages', {
      token: agent.token, expected, data: { clientMessageId: randomUUID(), expectedCaseRevision: revision, visibility,
        plainText: 'Synthetic message at revision ' + revision, ...extra },
    });
    const originalInternal = (await send(1, 'internal')).body;
    const originalPublic = (await send(2, 'public')).body;
    await send(3, 'public', { correctsMessageId: originalInternal.messageId }, 422);
    const privateFix = (await send(3, 'internal', { correctsMessageId: originalInternal.messageId })).body;
    const publicFix = (await send(4, 'public', { correctsMessageId: originalPublic.messageId })).body;
    for (let revision = 5; revision < 55; revision++) await send(revision, 'internal');

    const token = supervisor.token;
    const latest = (await request(base, 'GET', detailPath, { token })).body;
    assert.equal(latest.item.revision, 55);
    assert.equal(latest.events.length, 50);
    assert.ok(latest.nextEventCursor);
    const next = detailPath + '/history?before=' + encodeURIComponent(latest.nextEventCursor);
    await send(55, 'internal');
    const earlier = (await request(base, 'GET', next, { token })).body;
    assert.deepEqual((await request(base, 'GET', next, { token })).body, earlier);
    const history = [...earlier.events, ...latest.events];
    assert.deepEqual(history.map(event => event.revision), Array.from({ length: 55 }, (_, index) => index + 1));
    assert.equal(earlier.events[0].kind, 'created');
    assert.equal(earlier.nextEventCursor, null);
    assert.deepEqual(history[3].details, {
      messageId: privateFix.messageId, visibility: 'internal', correctsMessageId: originalInternal.messageId,
    });
    assert.deepEqual(history[4].details, {
      messageId: publicFix.messageId, visibility: 'public', correctsMessageId: originalPublic.messageId,
    });
    const projection = await project(created.body.id);
    assert.deepEqual(projection.map(row => [row.id, row.position, row.corrects_message_id]),
      [[originalPublic.messageId, 1, null], [publicFix.messageId, 2, originalPublic.messageId]]);

    await request(base, 'GET', next, { expected: 401 });
    await request(base, 'GET', next, { token: peer.token, expected: 400 });
    await request(base, 'GET', next, { token: outsider.token, expected: 404 });
    await request(base, 'GET', next.replace(created.body.id, intake.body.id), { token, expected: 400 });
    await request(base, 'GET', next + 'x', { token, expected: 400 });
    await request(base, 'GET', next + '&before=second', { token, expected: 400 });
    await request(base, 'DELETE', '/v1/session', { token, expected: 204 });
    await request(base, 'GET', next, { token, expected: 401 });
  });
}
