import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { Client } from 'pg';
import { createProfile, dbUrl, freePort, hex, initializeDatabase, startPostgres, stopPostgres } from './local-postgres.mjs';

const bin = process.env.SF_PG_BIN;
const serial = process.argv[2];
const apk = process.argv[3];
const historyOnly = process.argv[4] === '--history-only';
const threadDenialOnly = process.argv[4] === '--thread-denial-only';
const previousApk = historyOnly || threadDenialOnly ? undefined : process.argv[4];
const adb = join(process.env.ANDROID_HOME ?? '', 'platform-tools', 'adb.exe');
const packageId = 'local.supportflow.supportflow.dev';
const activity = packageId + '/local.supportflow.supportflow.MainActivity';
const port = 54721;
const base = 'http://127.0.0.1:' + port;
const owner = { username: 'demo.owner', password: hex().slice(0, 20) };
const first = { username: 'demo.alpha', password: hex().slice(0, 20) };
const second = { username: 'demo.beta', password: hex().slice(0, 20) };
const supervisor = { username: 'demo.supervisor', password: hex().slice(0, 20) };
const subject = 'Cracked display carton';
const offlineSubject = 'Synthetic offline intake';
const upgradeSubject = 'Synthetic draft from previous version';
assert.ok(bin && serial && apk, 'Set SF_PG_BIN, then pass the dedicated emulator serial and debug APK path.');

function device(...args) {
  const timeout = args[0] === 'install' ? 60_000 : 12_000;
  const result = spawnSync(adb, ['-s', serial, ...args], { timeout, encoding: 'utf8', windowsHide: true });
  if (result.status !== 0) {
    throw Error('ADB command failed: ' + args.slice(0, 2).join(' ') + ' (' +
      (result.error?.code ?? result.status) + ')');
  }
  return result.stdout;
}

async function until(name, check, ms = 25_000) {
  const deadline = Date.now() + ms;
  do {
    try {
      const result = await check();
      if (result) return result;
    } catch {
      // Native nodes and API readiness may be temporarily unavailable during transitions.
    }
    await delay(180);
  } while (Date.now() < deadline);
  throw Error('Timed out waiting for ' + name);
}

function ui() {
  const status = device('shell', 'uiautomator', 'dump', '/data/local/tmp/supportflow-ui.xml');
  if (!status.includes('dumped to: /data/local/tmp/supportflow-ui.xml')) {
    throw Error('Android accessibility snapshot is temporarily unavailable.');
  }
  const xml = device('shell', 'cat', '/data/local/tmp/supportflow-ui.xml');
  return [...xml.matchAll(/<node\b[^>]+>/g)].map(([node]) => Object.fromEntries(
    [...node.matchAll(/([\w-]+)="([^"]*)"/g)].map(([, key, value]) => [key, value]),
  ));
}

function findLabel(nodes, label) {
  return nodes.find(node => node.text === label || node['content-desc'] === label) ??
    nodes.find(node => node['content-desc']?.split(/&#10;|, /).includes(label));
}
const visible = label => until(label, () => findLabel(ui(), label));
function tapNode(node) {
  const [left, top, right, bottom] = [...node.bounds.matchAll(/\d+/g)].map(([number]) => Number(number));
  device('shell', 'input', 'tap', String(Math.round((left + right) / 2)), String(Math.round((top + bottom) / 2)));
}
async function tap(label) { tapNode(await visible(label)); }

async function reach(label) {
  return until('scroll to ' + label, () => {
    const node = findLabel(ui(), label);
    if (node) return node;
    const [width, height] = device('shell', 'wm', 'size').trim().match(/\d+x\d+$/)[0].split('x').map(Number);
    const x = String(Math.round(width * 0.48));
    device('shell', 'input', 'swipe', x, String(Math.round(height * 0.77)), x,
      String(Math.round(height * 0.49)), '320');
    return false;
  }, 40_000);
}

async function reachAndTap(label) { tapNode(await reach(label)); }

async function openNewCase() {
  await until('new case form', () => {
    const nodes = ui();
    if (nodes.some(node => node['content-desc'] === 'New case' && node.clickable === 'false')) {
      return true;
    }
    const open = nodes.find(node => node['content-desc'] === 'New case' && node.clickable === 'true');
    if (open) tapNode(open);
    return false;
  }, 40_000);
}

async function field(index, value) {
  const fields = await until('editable field ' + index, () => {
    const nodes = ui().filter(node => node.class === 'android.widget.EditText');
    return nodes.length > index ? nodes : null;
  });
  tapNode(fields[index]);
  device('shell', 'input', 'text', value.replaceAll(' ', '%s'));
}

async function signIn(account) {
  await visible('Sign in to your support desk');
  await field(0, account.username);
  await field(1, account.password);
  device('shell', 'input', 'keyevent', '4');
  await tap('Sign in');
  await visible('Inbox');
}
async function screenshot(name) {
  const result = spawnSync(adb, ['-s', serial, 'exec-out', 'screencap', '-p'],
    { maxBuffer: 12_000_000, timeout: 12_000 });
  assert.equal(result.status, 0);
  assert.ok(result.stdout.length > 1024, 'Screenshot is empty');
  await writeFile(fileURLToPath(new URL('../../.runtime/' + name + '.png', import.meta.url)), result.stdout);
}

function setup(profile, command, payload) {
  const result = spawnSync(process.execPath, ['src/setup.ts', command], {
    env: { ...process.env, SF_DATABASE_URL: dbUrl(profile, 'owner') },
    input: payload ? JSON.stringify(payload) : undefined, encoding: 'utf8',
  });
  assert.equal(result.status, 0, result.stderr);
}

function startApi(profile) {
  return spawn(process.execPath, ['src/main.ts'], { stdio: ['ignore', 'ignore', 'ignore', 'ipc'],
    env: { ...process.env, SF_DATABASE_URL: dbUrl(profile, 'api'), SF_API_PORT: String(port),
      SF_CURSOR_SECRET: profile.cursor },
  });
}

async function stopApi(child) {
  if (!child || child.exitCode !== null || child.signalCode !== null) return;
  const exited = once(child, 'exit');
  child.send('shutdown', error => { if (error) child.kill(); });
  const stopDeadline = setTimeout(() => child.kill(), 3000);
  try { await exited; } finally { clearTimeout(stopDeadline); }
}

async function countRecoveredCases(profile) {
  const client = new Client({ connectionString: dbUrl(profile, 'owner'), connectionTimeoutMillis: 2000 });
  await client.connect();
  try {
    const result = await client.query(
      'SELECT count(*)::int AS count FROM sf.cases WHERE subject = $1', [offlineSubject],
    );
    return result.rows[0].count;
  } finally {
    await client.end();
  }
}

async function verifyCaseWork(id) {
  await reachAndTap('Case actions');
  await reachAndTap('Claim case');
  await reachAndTap('Start work');
  await reach('Work started');
  await tap('Thread');
  await visible('No entries yet');
  await field(0, 'Synthetic internal troubleshooting');
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Record entry');
  await visible('Synthetic internal troubleshooting');

  const login = await fetch(base + '/v1/session', { method: 'POST',
    headers: { 'content-type': 'application/json' }, body: JSON.stringify(first), signal: AbortSignal.timeout(5000),
  });
  assert.equal(login.status, 201);
  const { token } = await login.json();
  const path = base + '/v1/cases/' + id;
  const readCase = suffix => fetch(path + suffix, {
    headers: { authorization: 'Bearer ' + token }, signal: AbortSignal.timeout(5000),
  });
  const detail = await readCase('');
  assert.equal(detail.status, 200);
  const { item } = await detail.json();
  const publicText = 'Synthetic peer public reply';
  const sent = await fetch(path + '/messages', { method: 'POST', signal: AbortSignal.timeout(5000),
    headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json' },
    body: JSON.stringify({ visibility: 'public', plainText: publicText, clientMessageId: randomUUID(),
      expectedCaseRevision: item.revision }),
  });
  assert.equal(sent.status, 201);
  const started = performance.now();
  await visible(publicText);
  console.log('Verified: installed Android thread received a second session reply in ' +
    Math.round(performance.now() - started) + 'ms from commit response to accessibility snapshot.');
  await screenshot('android-p1-thread');

  await reachAndTap('Correct entry 1');
  await field(0, 'Synthetic internal correction');
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Record entry');
  await reach('Corrects entry 1');
  await screenshot('android-correction');
  const observed = await readCase('/messages');
  assert.equal(observed.status, 200);
  const { items } = await observed.json();
  assert.equal(items[0].plainText, 'Synthetic internal troubleshooting');
  const fix = items.find(item => item.plainText === 'Synthetic internal correction');
  assert.equal(fix?.correctsMessageId, items[0].id);
  assert.equal(fix?.correctsSequence, items[0].sequence);
  assert.equal(fix?.visibility, 'internal');
  console.log('Verified: Android saved a linked correction with the original audience and both entries persisted.');

  await tap('Overview');
  let resolve = findLabel(ui(), 'Resolve case');
  if (!resolve) {
    await reachAndTap('Case actions');
    resolve = await reach('Resolve case');
  }
  tapNode(resolve);
  await field(0, 'Synthetic investigation complete');
  device('shell', 'input', 'keyevent', '4');
  const confirm = await until('resolve confirmation', () =>
    ui().find(node => node['content-desc'] === 'Resolve case' && node.clickable === 'true'));
  tapNode(confirm);
  await reach('Synthetic investigation complete');
  console.log('Verified: assigned agent resolved the case with an outcome and summary.');
}

async function upgradeApp(id) {
  await tap('Back');
  await openNewCase();
  await field(0, upgradeSubject);
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Save draft');
  await reach('Draft saved on this device');
  const before = device('shell', 'dumpsys', 'package', packageId);
  assert.match(before, /versionName=0\.2\.0\b/);
  device('shell', 'am', 'force-stop', packageId);
  device('install', '-r', apk);
  const after = device('shell', 'dumpsys', 'package', packageId);
  assert.match(after, /versionName=0\.3\.0\b/);
  device('shell', 'am', 'start', '-n', activity);
  await visible('Inbox');
  await tap(subject);
  let retried = false;
  await until('case details after APK upgrade', () => {
    const nodes = ui();
    if (findLabel(nodes, id)) return true;
    const retry = findLabel(nodes, 'Try again');
    if (retry && !retried) {
      retried = true;
      console.log('Android offered a case detail retry after the APK upgrade. Retrying once.');
      tapNode(retry);
    }
    return false;
  }, 40_000);
  await tap('Back');
  await openNewCase();
  await visible(upgradeSubject);
  await reachAndTap('Create case');
  await reach('Case opened');
  console.log('Verified: signed debug APK upgrade preserved the Android session, case ID, and saved draft.');
}

async function reopenCase() {
  await signIn(supervisor);
  await tap(subject);
  await reachAndTap('Case actions');
  await reachAndTap('Reopen case');
  await field(0, 'Synthetic recurrence requires review');
  device('shell', 'input', 'keyevent', '4');
  const confirm = await until('reopen confirmation', () =>
    ui().find(node => node['content-desc'] === 'Reopen case' && node.clickable === 'true'));
  tapNode(confirm);
  await reach('Synthetic recurrence requires review');
  console.log('Verified: supervisor reopened the resolved case with rationale.');
}

async function verifyCaseHistory() {
  const historySubject = 'Synthetic long case history';
  const jsonHeader = { 'content-type': 'application/json' };
  const login = await fetch(base + '/v1/session', {
    method: 'POST', headers: jsonHeader, body: JSON.stringify(supervisor), signal: AbortSignal.timeout(5000),
  });
  assert.equal(login.status, 201);
  const { token } = await login.json();
  const headers = { ...jsonHeader, authorization: 'Bearer ' + token };
  const created = await fetch(base + '/v1/cases', {
    method: 'POST', headers: { ...headers, 'idempotency-key': randomUUID() }, signal: AbortSignal.timeout(5000),
    body: JSON.stringify({ subject: historySubject, category: 'other', priority: 'normal' }),
  });
  assert.equal(created.status, 201);
  const { id } = await created.json();
  for (let revision = 1; revision < 55; revision++) {
    const sent = await fetch(base + '/v1/cases/' + id + '/messages', {
      method: 'POST', headers, signal: AbortSignal.timeout(5000),
      body: JSON.stringify({ visibility: 'internal', plainText: 'Synthetic history entry ' + revision,
        clientMessageId: randomUUID(), expectedCaseRevision: revision }),
    });
    assert.equal(sent.status, 201);
    assert.equal((await sent.json()).caseRevision, revision + 1);
  }
  await tap('Refresh inbox');
  await tap(historySubject);
  const load = await reach('Load earlier');
  assert.equal(load.clickable, 'true');
  tapNode(load);
  await reach('Beginning of case history.');
  await reach('Case opened');
  console.log('Verified: Android exposed the Load earlier action and reached intake on the 55-event case.');
}

async function verifyThreadDenial(profile) {
  async function post(path, body, expected, headers = {}) {
    const reply = await fetch(base + path, {
      method: 'POST', headers: { 'content-type': 'application/json', ...headers },
      body: JSON.stringify(body), signal: AbortSignal.timeout(5000),
    });
    assert.equal(reply.status, expected);
    return reply.json();
  }

  const lead = await post('/v1/session', supervisor, 201);
  const agent = await post('/v1/session', second, 201);
  const headers = { authorization: 'Bearer ' + lead.token };
  const subject = 'Damaged lamp shade at pickup';
  const replyText = 'We reserved a replacement for Friday pickup.';
  const noteText = 'Hold the replacement at the service desk.';
  const correctionText = 'Move the replacement to the west desk.';
  const { id } = await post('/v1/cases', { subject, category: 'product', priority: 'normal' }, 201,
    { ...headers, 'idempotency-key': randomUUID() });
  const path = '/v1/cases/' + id;
  const assigned = await post(path + '/actions', {
    action: 'assign', assigneeId: agent.session.id, expectedCaseRevision: 1,
  }, 200, { ...headers, 'idempotency-key': randomUUID() });
  assert.equal(assigned.assigneeId, agent.session.id);
  await signIn(second);
  await tap(subject);
  await tap('Thread');

  await reachAndTap('Public reply');
  await field(0, replyText);
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Record entry');
  await visible('Record this as a public reply?');
  await tap('Record entry');
  await reach(replyText);

  await field(0, noteText);
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Record entry');
  await reachAndTap('Correct entry 2');
  await field(0, correctionText);
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Record entry');
  await reach('Corrects entry 2');
  const draft = 'Check the stockroom after the afternoon delivery.';
  await field(0, draft);
  device('shell', 'input', 'keyevent', '4');
  await reachAndTap('Save draft');
  await reach('Draft saved on this device');

  setup(profile, 'revoke', { owner, agent: { username: second.username } });
  const deniedAt = performance.now();
  await visible('Sign in to your support desk');
  const nodes = ui();
  for (const label of [replyText, noteText, correctionText, draft, 'Record entry', 'Save draft']) {
    assert.equal(findLabel(nodes, label), undefined);
  }
  const read = (token) => fetch(base + path + '/messages', {
    headers: { authorization: 'Bearer ' + token }, signal: AbortSignal.timeout(5000),
  });
  assert.equal((await read(agent.token)).status, 401);
  const observed = await read(lead.token);
  assert.equal(observed.status, 200);
  const { items } = await observed.json();
  assert.deepEqual(items.map(item => [item.plainText, item.visibility, item.senderId]), [
    [replyText, 'public', agent.session.id], [noteText, 'internal', agent.session.id],
    [correctionText, 'internal', agent.session.id],
  ]);
  assert.equal(items[2].correctsMessageId, items[1].id);

  const client = new Client({ connectionString: dbUrl(profile, 'api'), connectionTimeoutMillis: 2000 });
  await client.connect();
  try {
    const result = await client.query('SELECT id, plain_text FROM sf.case_public_thread WHERE case_id = $1', [id]);
    assert.deepEqual(result.rows, [{ id: items[0].id, plain_text: replyText }]);
  } finally {
    await client.end();
  }
  console.log('Verified: Android recorded one reply, one note and one internal correction as the assigned agent. ' +
    'On grant removal the app concealed the thread, composer and saved draft (' +
    (performance.now() - deniedAt).toFixed(0) + ' ms including independent reads). ' +
    'The supervisor read three entries and the public projection contained the reply once.');
}

assert.equal(device('emu', 'avd', 'name').split(/[\r\n]+/)[0], 'SupportFlow_V3_QA',
  'Use the disposable SupportFlow AVD.');
assert.ok(!device('reverse', '--list').includes('tcp:' + port), 'The verification port is mapped already.');
await freePort(port);
const profile = await createProfile(bin, 'supportflow_test_' + randomUUID().slice(0, 8),
  await freePort(0), port);
let api;
let mapped = false;
let installed = false;
try {
  console.log('Starting the isolated SupportFlow database.');
  await startPostgres(bin, profile);
  await initializeDatabase(profile);
  setup(profile, 'migrate');
  setup(profile, 'bootstrap', { owner, business: 'Synthetic Support Desk', site: 'North Desk' });
  setup(profile, 'enroll', { owner, agent: first });
  setup(profile, 'enroll', { owner, agent: second });
  setup(profile, 'enroll', { owner, agent: supervisor, role: 'supervisor' });
  api = startApi(profile);
  await until('ready API', async () => (await fetch(base + '/readyz')).ok);
  console.log('API ready. Installing the APK on the dedicated emulator.');
  device('reverse', 'tcp:' + port, 'tcp:' + port);
  mapped = true;
  if (previousApk) device('install', '-r', '-d', previousApk);
  else device('install', '-r', apk);
  installed = true;
  device('shell', 'pm', 'clear', packageId);
  device('shell', 'am', 'start', '-n', activity);
  if (historyOnly) {
    await signIn(supervisor);
    await verifyCaseHistory();
  } else if (threadDenialOnly) {
    await verifyThreadDenial(profile);
  } else {
    await verifyInstalledStaffWorkflow();
  }
} finally {
  try {
    if (installed) device('shell', 'am', 'force-stop', packageId);
    if (mapped) device('reverse', '--remove', 'tcp:' + port);
  } finally {
    try { await stopApi(api); } finally { await stopPostgres(bin, profile); }
  }
}

async function verifyInstalledStaffWorkflow() {
  await signIn(first);
  await visible('No cases yet');
  await screenshot('android-empty-inbox');
  console.log('Verified: first synthetic agent signs in and sees the empty inbox.');

  await openNewCase();
  await field(0, subject);
  device('shell', 'input', 'keyevent', '4');
  await visible('Create case');
  await screenshot('android-create-case');
  await tap('Create case');
  const id = await until('case ID', () => ui().flatMap(node => [node.text, node['content-desc']])
    .find(value => /^[0-9a-f-]{36}$/.test(value ?? '')));
  await reach('Case opened');
  console.log('Verified: app created a case and opened the confirmed intake history.');
  if (previousApk) await upgradeApp(id);

  device('shell', 'am', 'force-stop', packageId);
  await stopApi(api);
  await stopPostgres(bin, profile);
  await startPostgres(bin, profile);
  api = startApi(profile);
  await until('restarted API', async () => (await fetch(base + '/readyz')).ok);
  device('shell', 'am', 'start', '-n', activity);
  await visible(subject);
  await tap('Sign out');
  await signIn(second);
  await tap(subject);
  await visible(id);
  await reach('Case opened');
  await screenshot('android-restarted-case');
  console.log('Verified: app cold launch restored the first session; a second agent opened the same case after API and PostgreSQL restart.');

  // Reopen the case overview at its initial scroll position before exercising P1 controls.
  await tap('Back');
  await tap(subject);
  await verifyCaseWork(id);

  await tap('Back');
  await openNewCase();
  await field(0, offlineSubject);
  device('shell', 'input', 'keyevent', '4');
  device('reverse', '--remove', 'tcp:' + port);
  mapped = false;
  await tap('Create case');
  await visible('Check submission');
  assert.equal(await countRecoveredCases(profile), 0);
  console.log('Verified: disconnected submission persisted a retry action without creating a database row.');
  device('shell', 'am', 'force-stop', packageId);
  device('reverse', 'tcp:' + port, 'tcp:' + port);
  mapped = true;
  device('shell', 'am', 'start', '-n', activity);
  await visible('Inbox');
  await openNewCase();
  await visible(offlineSubject);
  await tap('Check submission');
  await reach('Case opened');
  assert.equal(await countRecoveredCases(profile), 1);
  console.log('Verified: disconnected submission stayed on-device; cold restart preserved it and retry committed one case.');

  device('shell', 'input', 'keyevent', '3');
  setup(profile, 'revoke', { owner, agent: { username: second.username } });
  device('shell', 'am', 'start', '-n', activity);
  await visible('Sign in to your support desk');
  assert.ok(!ui().some(node => [node.text, node['content-desc']].includes(offlineSubject)));
  console.log('Verified: revoking the active agent while backgrounded cleared the case view on return.');
  await reopenCase();
  await tap('Back');
  await verifyCaseHistory();
  console.log('Android P0, P1 and case history passed.');
}
