import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { test } from 'node:test';
import { actionInput, messageInput, threadQuery } from '../src/work-contracts.ts';

test('actions reject unexpected fields and preserve bounded resolution rationale', () => {
  const key = randomUUID();
  assert.deepEqual(actionInput({ action: 'assign', expectedCaseRevision: 4, assigneeId: key }),
    { action: 'assign', expectedCaseRevision: 4, assigneeId: key });
  assert.deepEqual(actionInput({ action: 'resolve', expectedCaseRevision: 4, outcome: 'referred',
    reason: '  Escalated to the store team  ' }), {
    action: 'resolve', expectedCaseRevision: 4, outcome: 'referred', reason: 'Escalated to the store team',
  });
  for (const revision of ['1', 0, 2.5, 2_147_483_647]) {
    assert.throws(() => actionInput({ action: 'claim', expectedCaseRevision: revision }), { code: 'invalid_revision' });
  }
  assert.throws(() => actionInput({ action: 'start', expectedCaseRevision: 1, assigneeId: key }), { code: 'invalid_body' });
  assert.throws(() => actionInput({ action: 'assign', expectedCaseRevision: 1, assigneeId: 'not-id' }),
    { code: 'invalid_assignee' });
  assert.throws(() => actionInput({ action: 'resolve', expectedCaseRevision: 1, outcome: 'unknown', reason: 'Details' }),
    { code: 'invalid_outcome' });
  assert.throws(() => actionInput({ action: 'setPriority', expectedCaseRevision: 1, priority: 'unknown' }),
    { code: 'invalid_priority' });
  assert.throws(() => actionInput({ action: 'remove', expectedCaseRevision: 1 }), { code: 'invalid_action' });
});

test('messages require scoped client IDs and bounded plain text', () => {
  const base = { clientMessageId: randomUUID(), expectedCaseRevision: 1, visibility: 'internal' };
  assert.equal(messageInput({ ...base, plainText: '  First line\r\nSecond line  ' }).plainText, 'First line\nSecond line');
  assert.equal([...messageInput({ ...base, plainText: '😀'.repeat(800) }).plainText].length, 800);
  for (const plainText of [4, '😀'.repeat(801), 'a'.repeat(801), 'one\u0000two']) {
    assert.throws(() => messageInput({ ...base, plainText }), { code: 'invalid_message' });
  }
  assert.throws(() => messageInput({ ...base, plainText: 'Allowed text', clientMessageId: 'wrong' }),
    { code: 'invalid_operation_id' });
  assert.throws(() => messageInput({ ...base, plainText: 'Allowed text', senderId: randomUUID() }),
    { code: 'invalid_body' });
});

test('thread pagination accepts one bounded limit and a single continuation', () => {
  assert.deepEqual(threadQuery(new URLSearchParams('limit=50&after=opaque')), { limit: 50, cursor: 'opaque', backwards: false });
  assert.deepEqual(threadQuery(new URLSearchParams('latest=true')), { limit: 25, cursor: null, backwards: true });
  assert.deepEqual(threadQuery(new URLSearchParams('before=signed')), { limit: 25, cursor: 'signed', backwards: true });
  for (const query of ['limit=0', 'after=a&after=b', 'visibility=public', 'caseId=other', 'after=a&before=b', 'latest=false', 'latest=true&after=a']) {
    assert.throws(() => threadQuery(new URLSearchParams(query)), { code: 'invalid_query' });
  }
});
