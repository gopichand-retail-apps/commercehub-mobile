import { spawn, spawnSync } from 'node:child_process';
import { access } from 'node:fs/promises';
import { join } from 'node:path';
import {
  createProfile, dbUrl, freePort, getProfile, initializeDatabase, startPostgres, stopPostgres,
} from './local-postgres.mjs';

const name = 'supportflow_local';
const bin = process.env.SF_PG_BIN;
const command = process.argv[2];
if (!bin || !['init', 'start', 'stop', 'migrate', 'bootstrap', 'enroll', 'revoke', 'recover', 'api'].includes(command)) {
  throw Error('Set SF_PG_BIN, then choose init, start, stop, migrate, bootstrap, enroll, revoke, recover or api.');
}
await access(join(bin, process.platform === 'win32' ? 'pg_ctl.exe' : 'pg_ctl'));
const profile = command === 'init'
  ? await createProfile(bin, name, await freePort(54722), await freePort(54721)) : await getProfile(name);

if (command === 'init') {
  await startPostgres(bin, profile);
  try {
    await initializeDatabase(profile);
    runSetup('migrate');
  } finally {
    await stopPostgres(bin, profile);
  }
} else if (command === 'start') {
  await startPostgres(bin, profile);
} else if (command === 'stop') {
  await stopPostgres(bin, profile);
} else if (command === 'api') {
  await freePort(profile.apiPort);
  const child = spawn(process.execPath, ['src/main.ts'], {
    stdio: ['inherit', 'inherit', 'inherit', 'ipc'],
    env: { ...process.env, SF_DATABASE_URL: dbUrl(profile, 'api'), SF_API_PORT: String(profile.apiPort),
      SF_CURSOR_SECRET: profile.cursor },
  });
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.once(signal, () => {
      if (child.connected) child.send('shutdown', error => {
        if (error) child.kill(signal);
      });
    });
  }
  child.on('exit', code => { process.exitCode = code ?? 0; });
} else {
  runSetup(command);
}

function runSetup(mode) {
  const result = spawnSync(process.execPath, ['src/setup.ts', mode], {
    stdio: 'inherit', env: { ...process.env, SF_DATABASE_URL: dbUrl(profile, 'owner') },
  });
  if (result.status !== 0) process.exitCode = 1;
}
