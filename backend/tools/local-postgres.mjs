import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdir, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Client } from 'pg';

const runtime = fileURLToPath(new URL('../../.runtime/', import.meta.url));
const executable = name => process.platform === 'win32' ? name + '.exe' : name;
export const hex = () => randomBytes(32).toString('hex');

export async function freePort(port) {
  const endpoint = createServer();
  endpoint.listen({ host: '127.0.0.1', port, exclusive: true });
  return new Promise((resolve, reject) => {
    endpoint.once('error', reject);
    endpoint.once('listening', () => {
      const selected = endpoint.address().port;
      endpoint.close(error => error ? reject(error) : resolve(selected));
    });
  });
}

async function profilePath(name) {
  if (!/^supportflow_(local|(?:test|restore)_[a-z\d]{8,32})$/.test(name)) throw Error('Invalid profile');
  await mkdir(runtime, { recursive: true });
  if (resolve(await realpath(runtime)) !== resolve(runtime)) throw Error('Runtime directory must be local');
  return join(runtime, name);
}

export function runPg(bin, name, args, options = {}) {
  const result = spawnSync(join(bin, executable(name)), args, {
    encoding: 'utf8', timeout: 60_000, windowsHide: true, ...options,
  });
  if (result.error || result.status !== 0) {
    throw Error(name + ' failed. Check the isolated PostgreSQL log and configuration.');
  }
  return result.stdout;
}

export async function createProfile(bin, name, pgPort, apiPort) {
  const path = await profilePath(name);
  await mkdir(path);
  const credentials = { name, pgPort, apiPort, admin: hex(), owner: hex(), api: hex(), cursor: hex() };
  const pwfile = join(path, 'init-password');
  await writeFile(pwfile, credentials.admin, { flag: 'wx', mode: 0o600 });
  try {
    runPg(bin, 'initdb', ['-D', join(path, 'pgdata'), '-U', 'supportflow_admin', '--encoding=UTF8',
      '--locale=C', '--auth-host=scram-sha-256', '--auth-local=scram-sha-256', '--pwfile=' + pwfile]);
  } finally {
    await rm(pwfile);
  }
  await writeFile(join(path, 'profile.json'), JSON.stringify(credentials), { flag: 'wx', mode: 0o600 });
  return credentials;
}

export async function getProfile(name) {
  const path = await profilePath(name);
  if (resolve(await realpath(path)) !== resolve(path)) throw Error('Profile must be local');
  const profile = JSON.parse(await readFile(join(path, 'profile.json'), 'utf8'));
  if (profile.name !== name || ![profile.pgPort, profile.apiPort].every(
    port => Number.isInteger(port) && port >= 1024 && port <= 65535,
  ) || ![profile.admin, profile.owner, profile.api, profile.cursor].every(key => /^[a-f0-9]{64}$/.test(key))) {
    throw Error('Invalid SupportFlow profile configuration');
  }
  return profile;
}

export function dbUrl(profile, role, db = profile.name) {
  return 'postgresql://supportflow_' + role + ':' + profile[role] + '@127.0.0.1:' + profile.pgPort + '/' + db;
}

export async function startPostgres(bin, profile) {
  await freePort(profile.pgPort);
  const path = await profilePath(profile.name);
  // On Windows the detached server can hold pg_ctl's capture pipe open until the parent times out.
  runPg(bin, 'pg_ctl', ['start', '-w', '-t', '25', '-D', join(path, 'pgdata'), '-l', join(path, 'postgres.log'),
    '-o', '-h 127.0.0.1 -p ' + profile.pgPort + ' -c max_connections=20'], { stdio: 'ignore' });
}

export async function stopPostgres(bin, profile) {
  const path = await profilePath(profile.name);
  const data = join(path, 'pgdata');
  const existing = spawnSync(join(bin, executable('pg_ctl')), ['status', '-D', data], { encoding: 'utf8' });
  if (existing.status === 3) return;
  if (existing.status !== 0) throw Error('PostgreSQL process identity is unavailable');
  runPg(bin, 'pg_ctl', ['stop', '-w', '-t', '25', '-m', 'fast', '-D', data]);
}

export async function initializeDatabase(profile) {
  const client = new Client({ connectionString: dbUrl(profile, 'admin', 'postgres'), connectionTimeoutMillis: 2000 });
  await client.connect();
  try {
    // Profile inputs are generated internally as fixed-length hexadecimal passwords and allowlisted SQL names.
    for (const role of ['owner', 'api']) {
      await client.query("CREATE ROLE supportflow_" + role + " LOGIN PASSWORD '" + profile[role] + "'");
    }
    await client.query('CREATE DATABASE ' + profile.name + ' OWNER supportflow_owner');
    await client.query('REVOKE ALL ON DATABASE ' + profile.name + ' FROM PUBLIC');
    await client.query('GRANT CONNECT ON DATABASE ' + profile.name + ' TO supportflow_api');
  } finally {
    await client.end();
  }
}
