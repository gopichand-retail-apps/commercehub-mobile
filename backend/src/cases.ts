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
type CaseEvent = { kind: string; revision: number; actorId: string; recordedAt: Date; details: object | null };

export async function createCase(client: PoolClient, actor: Principal, operationId: string | undefined, input: unknown) {
  requireAgent(actor);
  if (!operationId || !uuid.test(operationId)) throw new ApiError(400, 'invalid_operation_id');
  const payload = createInput(input);
  const fingerprint = digest(JSON.stringify(payload));
  const scope = [actor.businessId, actor.siteId, actor.id, operationId];
  // Serialize local intake within a site so the snapshot watermark never skips an in-flight lower number.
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

export async function caseDetail(client: PoolClient, actor: Principal, id: string) {
  const { messageSequence: _, publicSequence: _public, ...item } = await readCase(client, actor, id);
  const events = (await client.query<CaseEvent>(
    'SELECT kind, revision, actor_id AS "actorId", recorded_at AS "recordedAt", details FROM sf.case_events WHERE ' +
      byScope + ' AND case_id = $3 ORDER BY revision DESC LIMIT 50', [actor.businessId, actor.siteId, id],
  )).rows;
  return { item, events: events.reverse() };
}

type Filters = ReturnType<typeof listInput>;
type Cursor = { snapshot: string; updatedAt: string; id: string; validUntil: number };
const cursorTtl = 15 * 60_000;

export async function listCases(client: PoolClient, actor: Principal, filters: Filters, key: string) {
  requireAgent(actor);
  const binding = [actor.businessId, actor.siteId, actor.id, filters.search, filters.priority, filters.limit,
    ...(filters.status || filters.assignment ? [filters.status ?? '', filters.assignment ?? ''] : [])];
  const cursor = filters.cursor === null ? null : decodeCursor<Cursor>(key, binding, filters.cursor);
  if (cursor && cursor.validUntil < Date.now()) throw new ApiError(400, 'cursor_expired');
  const scope = [actor.businessId, actor.siteId];
  const snapshot = cursor?.snapshot ?? (await client.query<{ watermark: string }>(
    'SELECT coalesce(max(intake_number), 0) AS watermark FROM sf.cases WHERE ' + byScope, scope,
  )).rows[0]?.watermark ?? '0';

  const results = (await client.query<Case>(
    'SELECT ' + caseProjection + ' FROM sf.cases WHERE ' + byScope +
      " AND intake_number <= $3 AND ($4 = '' OR strpos(lower(subject), lower($4)) > 0)" +
      " AND ($5 = '' OR priority = $5)" +
      ' AND ($6::timestamptz IS NULL OR (updated_at, id) < ($6::timestamptz, $7::uuid))' +
      " AND ($9 = '' OR status = $9) AND ($10 = '' OR ($10 = 'mine' AND assignee_id = $11)" +
      " OR ($10 = 'unassigned' AND assignee_id IS NULL)) ORDER BY updated_at DESC, id DESC LIMIT $8",
    [...scope, snapshot, filters.search, filters.priority, cursor?.updatedAt ?? null, cursor?.id ?? null,
      filters.limit + 1, filters.status ?? '', filters.assignment ?? '', actor.id],
  )).rows;
  const more = results.length > filters.limit;
  const items = results.slice(0, filters.limit);
  const last = items.at(-1);
  let nextCursor: string | null = null;
  if (more && last) {
    const next: Cursor = { snapshot, id: last.id, updatedAt: last.updatedAt.toISOString(),
      validUntil: cursor?.validUntil ?? Date.now() + cursorTtl };
    nextCursor = encodeCursor(key, binding, next);
  }
  return { items, nextCursor };
}
