import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ApiError, boundedText, createInput, credentials, listInput, object } from '../src/contracts.ts';
import { admission } from '../src/http.ts';
import { database } from '../src/db.ts';

test('validates independent case fields without accepting owner data', () => {
  const result = createInput({ subject: ' Damaged carton 😀 ', category: 'product', priority: 'normal' });
  assert.deepEqual(result, { subject: 'Damaged carton 😀', category: 'product', priority: 'normal', orderReference: null });
  for (const value of [null, [], { businessId: 'elsewhere' }]) {
    assert.throws(() => createInput(value), { code: 'invalid_body' });
  }
  assert.throws(() => createInput({ subject: 'bad', category: 'missing', priority: 'missing', orderReference: null }),
    (error: unknown) => error instanceof ApiError && Object.keys(error.fields ?? {}).length === 4);
  assert.equal(boundedText('bad\u0000', 1, 40), null);
  assert.equal(boundedText('\ud800', 1, 40), null);
  assert.equal(boundedText(5, 1, 40), null);
  assert.equal(boundedText(' '.repeat(81), 1, 40), null);
  assert.deepEqual(object(JSON.parse('{"subject":"allowed"}'), ['subject']), { subject: 'allowed' });
});

test('bounds request parameters and normalizes normalized credentials', () => {
  assert.deepEqual(listInput(new URLSearchParams()), { search: '', priority: '', limit: 25, cursor: null });
  assert.deepEqual(listInput(new URLSearchParams('q=carton&priority=urgent&limit=50&cursor=next')),
    { search: 'carton', priority: 'urgent', limit: 50, cursor: 'next' });
  for (const query of ['q=x&q=y', 'limit=51', 'limit=0', 'priority=fake', 'q=%00', 'siteId=x']) {
    assert.throws(() => listInput(new URLSearchParams(query)), { code: 'invalid_query' });
  }
  assert.deepEqual(credentials({ username: ' AGENT.A ', password: 'synthetic-example' }),
    { username: 'agent.a', password: 'synthetic-example' });
  assert.throws(() => credentials({ username: 'x', password: 42 }), { code: 'invalid_credentials_input' });
  assert.throws(() => credentials({ username: 'agent', password: 'x' }), { code: 'invalid_credentials_input' });
});

test('bounds admission windows and denies non-owned database configuration', async () => {
  const gate = admission(60_000, 2);
  gate();
  gate();
  assert.throws(gate, { code: 'try_later' });
  const original = process.env.SF_DATABASE_URL;
  try {
    for (const url of [
      'postgresql://supportflow_api:x@127.0.0.1:12345/commercehub',
      'postgresql://supportflow_api:x@db.example:12345/supportflow_local',
      'postgresql://supportflow_owner:x@127.0.0.1:12345/supportflow_local',
      'postgresql://supportflow_api@127.0.0.1:12345/supportflow_local',
      'postgresql://supportflow_api:x@127.0.0.1:12345/supportflow_local?sslmode=require',
    ]) {
      process.env.SF_DATABASE_URL = url;
      assert.throws(() => database('api'), /dedicated loopback/);
    }
    process.env.SF_DATABASE_URL = 'postgresql://supportflow_api:x@127.0.0.1:12345/supportflow_test_abcdef12';
    await database('api').end();
  } finally {
    if (original === undefined) delete process.env.SF_DATABASE_URL;
    else process.env.SF_DATABASE_URL = original;
  }
});
