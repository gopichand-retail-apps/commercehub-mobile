import { randomUUID } from 'node:crypto';
import type { PoolClient } from 'pg';
import { ApiError, createInput, uuid } from './contracts.ts';
import type { listInput } from './contracts.ts';
import { digest, requireAgent } from './identity.ts';
import type { Principal } from './identity.ts';
import { decodeCursor, encodeCursor } from './cursor.ts';
import type { CaseStatus } from './work-contracts.ts';

export const caseProjection = 'id, subject, category, priority, status, source, revision, creator_id AS "creatorId", ' +
  'order_reference AS "orderReference", updated_at AS "updatedAt", assignee_id AS "assigneeId", ' +
  '(SELECT username FROM sf.accounts WHERE id = cases.assignee_id) AS "assigneeName"';
export const byScope = 'business_id = $1 AND site_id = $2';
export type Case = ReturnType<typeof createInput> & {
  id: string; status: CaseStatus; source: 'manual'; revision: number; creatorId: string; updatedAt: Date;
  assigneeId: string | null; assigneeName: string | null;
};

export async function createCase(client: PoolClient, actor: Principal, operationId: string | undefined, input: unknown) {
  requireAgent(actor);
  if (!operationId || !uuid.test(operationId)) throw new ApiError(400, 'invalid_operation_id');
  const payload = createInput(input);
  const fingerprint = digest(JSON.stringify(payload));
  const scope = [actor.businessId, actor.siteId, actor.id, operationId];
  // Serialize intake receipt checks so concurrent submissions with the same key replay the committed case.
  await client.query('SELECT pg_advisory_xact_lock(hashtextextended($1, 0))', ['intake:' + actor.siteId]);
  const receipt = (await client.query<{ fingerprint: string; response: Case }>(
    'SELECT fingerprint, response FROM sf.case_receipts WHERE ' + byScope + ' AND actor_id = $3 AND operation_id = $4',
    scope,
  )).rows[0];
  if (receipt) {
    if (receipt.fingerprint !== fingerprint) throw new ApiError(409, 'operation_conflict');
    return { item: receipt.response, replay: true };
  }
  const id = randomUUID();
  const item = (await client.query<Case>(
    'INSERT INTO sf.cases (id, business_id, site_id, creator_id, subject, category, priority, order_reference) ' +
      'VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING ' + caseProjection,
    [id, actor.businessId, actor.siteId, actor.id, payload.subject, payload.category, payload.priority,
      payload.orderReference],
  )).rows[0];
  if (!item) throw new Error('Case insert failed');
  await client.query(
    'INSERT INTO sf.case_events (business_id, site_id, case_id, revision, actor_id, kind) ' +
      "VALUES ($1, $2, $3, 1, $4, 'created')", [actor.businessId, actor.siteId, id, actor.id],
  );
  await client.query(
    'INSERT INTO sf.case_receipts (business_id, site_id, actor_id, operation_id, case_id, fingerprint, response) ' +
      'VALUES ($1, $2, $3, $4, $5, $6, $7)', [...scope, id, fingerprint, JSON.stringify(item)],
  );
  return { item, replay: false };
}

export async function readCase(client: PoolClient, actor: Principal, id: string, lock = 'read') {
  requireAgent(actor);
  const args = [actor.businessId, actor.siteId, id];
  const fields = 'message_sequence AS "messageSequence", public_sequence AS "publicSequence"';
  const item = (await client.query<Case & { messageSequence: number; publicSequence: number }>(
    'SELECT ' + caseProjection + ', ' + fields + ' FROM sf.cases WHERE ' + byScope + ' AND id = $3' +
      (lock === 'write' ? ' FOR UPDATE' : ' FOR SHARE'), args,
  )).rows[0];
  if (!item) throw new ApiError(404, 'case_unavailable');
  return item;
}

type Filters = ReturnType<typeof listInput>;
type Cursor = { snapshot: string; position: number };
type PositionedCase = Case & { position: number };

async function startInbox(client: PoolClient, actor: Principal, filters: Filters, cursor: Cursor) {
  // Reclaim a bounded batch without waiting on another request's cleanup.
  await client.query(
    'DELETE FROM sf.inbox_snapshots WHERE id IN (' +
      'SELECT id FROM sf.inbox_snapshots WHERE expires_at <= statement_timestamp()' +
      ' ORDER BY expires_at LIMIT 16 FOR UPDATE SKIP LOCKED)',
  );
  // One statement observes one version of membership and order, including the returned page.
  return (await client.query<PositionedCase>(`
    WITH eligible AS MATERIALIZED (
      SELECT id AS case_id, row_number() OVER (ORDER BY updated_at DESC, id DESC)::integer AS position
      FROM sf.cases WHERE ${byScope}
        AND ($4 = '' OR strpos(lower(subject), lower($4)) > 0)
        AND ($5 = '' OR priority = $5) AND ($6 = '' OR status = $6)
        AND ($7 = '' OR ($7 = 'mine' AND assignee_id = $3) OR ($7 = 'unassigned' AND assignee_id IS NULL))
    ), snapshot AS (
      INSERT INTO sf.inbox_snapshots (id, business_id, site_id, actor_id, expires_at)
      SELECT $8, $1, $2, $3, statement_timestamp() + interval '15 minutes'
      WHERE EXISTS (SELECT 1 FROM eligible WHERE position > $9)
      RETURNING id
    ), frozen AS (
      INSERT INTO sf.inbox_snapshot_cases (snapshot_id, position, case_id)
      SELECT snapshot.id, position, case_id FROM snapshot CROSS JOIN eligible WHERE position > $9
    )
    SELECT ${caseProjection}, position FROM eligible JOIN sf.cases ON cases.id = eligible.case_id
    WHERE position <= ($9::integer + 1) ORDER BY position`,
    [actor.businessId, actor.siteId, actor.id, filters.search, filters.priority, filters.status ?? '',
      filters.assignment ?? '', cursor.snapshot, filters.limit],
  )).rows;
}

async function continueInbox(client: PoolClient, actor: Principal, limit: number, cursor: Cursor) {
  const { rows } = await client.query<PositionedCase | { position: null }>(`
    SELECT page.* FROM sf.inbox_snapshots snapshot
    LEFT JOIN LATERAL (
      SELECT ${caseProjection}, position
      FROM sf.inbox_snapshot_cases entry JOIN sf.cases ON cases.id = entry.case_id
      WHERE entry.snapshot_id = snapshot.id AND cases.business_id = $2 AND cases.site_id = $3
        AND position > $5 ORDER BY position LIMIT $6
    ) page ON true
    WHERE snapshot.id = $1 AND snapshot.business_id = $2 AND snapshot.site_id = $3
      AND snapshot.actor_id = $4 AND snapshot.expires_at > statement_timestamp()
    ORDER BY page.position`,
    [cursor.snapshot, actor.businessId, actor.siteId, actor.id, cursor.position, limit + 1],
  );
  // A valid snapshot with no remaining accessible cases has one row with a null position.
  if (rows.length === 0) throw new ApiError(400, 'cursor_expired');
  return rows.filter(row => row.position !== null);
}

export async function listCases(client: PoolClient, actor: Principal, filters: Filters, key: string) {
  requireAgent(actor);
  const binding = ['inbox-snapshot', actor.businessId, actor.siteId, actor.id, filters.search, filters.priority,
    filters.status, filters.assignment, filters.limit];
  const cursor = filters.cursor === null
    ? { snapshot: randomUUID(), position: 0 }
    : decodeCursor<Cursor>(key, binding, filters.cursor);
  const results = filters.cursor === null
    ? await startInbox(client, actor, filters, cursor)
    : await continueInbox(client, actor, filters.limit, cursor);
  const page = results.slice(0, filters.limit);
  const last = page.at(-1);
  const nextCursor = results.length > filters.limit && last
    ? encodeCursor(key, binding, { ...cursor, position: last.position })
    : null;
  return { items: page.map(({ position: _position, ...item }) => item), nextCursor };
}
