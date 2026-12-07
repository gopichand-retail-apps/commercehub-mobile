import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { bootstrap, manageAgent, manageWorkforceIdentity } from './admin.ts';
import { workforceIssuer } from './workforce.ts';
import { ApiError } from './contracts.ts';
import { database, transaction } from './db.ts';

const pool = database('owner');
const command = process.argv[2];

async function migrate() {
  const migrations = [
    '001_initial.sql', '002_case_work.sql', '003_message_corrections.sql',
    '004_inbox_snapshots.sql', '005_inbox_snapshot_reuse.sql', '006_workforce_identity.sql',
  ];
  const requested = process.argv[3];
  const version = requested === undefined ? migrations.length : Number(requested);
  if (!Number.isInteger(version) || version < 1 || version > migrations.length) {
    throw new ApiError(400, 'invalid_migration_target');
  }
  await transaction(pool, async client => {
    await client.query('SELECT pg_advisory_xact_lock(170100)');
    await client.query('CREATE TABLE IF NOT EXISTS public.sf_migrations (version integer PRIMARY KEY, checksum text NOT NULL)');
    for (const [index, file] of migrations.slice(0, version).entries()) {
      const current = index + 1;
      const sql = await readFile(new URL('../migrations/' + file, import.meta.url), 'utf8');
      const checksum = createHash('sha256').update(sql).digest('hex');
      const applied = (await client.query<{ checksum: string }>(
        'SELECT checksum FROM public.sf_migrations WHERE version = $1', [current],
      )).rows[0];
      if (!applied) {
        await client.query(sql);
        await client.query('INSERT INTO public.sf_migrations VALUES ($1, $2)', [current, checksum]);
      } else if (applied.checksum !== checksum) {
        throw new ApiError(400, 'migration_checksum_mismatch');
      }
    }
  });
  return { version };
}

async function input() {
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of process.stdin) {
    length += chunk.length;
    if (length > 4096) throw new ApiError(400, 'input_too_large');
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8')) as unknown;
}

try {
  let result: unknown;
  if (command === 'migrate') result = await migrate();
  else if (command === 'bootstrap') result = await bootstrap(pool, await input());
  else if (command === 'enroll' || command === 'revoke' || command === 'recover') {
    result = await manageAgent(pool, command, await input());
  } else if (command === 'link-workforce' || command === 'unlink-workforce') {
    result = await manageWorkforceIdentity(pool, workforceIssuer(process.env.SF_AUTH_ISSUER),
      command === 'link-workforce', await input());
  } else {
    throw new ApiError(400, 'unknown_setup_command');
  }
  console.log(JSON.stringify(result));
} catch (error) {
  console.error(error instanceof ApiError ? error.code : 'Setup failed. Verify local configuration and JSON input.');
  process.exitCode = 1;
} finally {
  await pool.end();
}
