import type { PoolClient } from 'pg';
import { byScope, readCase } from './cases.ts';
import { ApiError } from './contracts.ts';
import { decodeCursor, encodeCursor } from './cursor.ts';
import type { Principal } from './identity.ts';

type CaseEvent = { kind: string; revision: number; actorId: string; recordedAt: Date; details: object | null };
const pageSize = 50;

async function eventPage(client: PoolClient, actor: Principal, id: string, key: string, cursor: string | null) {
  const binding = ['staff-history', actor.businessId, actor.siteId, actor.id, id];
  const before = cursor === null ? null : decodeCursor<{ revision: number }>(key, binding, cursor).revision;
  const { rows } = await client.query<CaseEvent>(
    'SELECT kind, revision, actor_id AS "actorId", recorded_at AS "recordedAt", details FROM sf.case_events WHERE ' +
      byScope + ' AND case_id = $3 AND ($4::integer IS NULL OR revision < $4) ORDER BY revision DESC LIMIT $5',
    [actor.businessId, actor.siteId, id, before, pageSize + 1],
  );
  const events = rows.slice(0, pageSize).reverse();
  const first = events[0];
  return {
    events,
    nextEventCursor: rows.length > pageSize && first ? encodeCursor(key, binding, { revision: first.revision }) : null,
  };
}

export async function caseDetail(client: PoolClient, actor: Principal, id: string, key: string) {
  const { messageSequence: _, publicSequence: _public, ...item } = await readCase(client, actor, id);
  return { item, ...await eventPage(client, actor, id, key, null) };
}

export async function earlierCaseHistory(
  client: PoolClient, actor: Principal, id: string, query: URLSearchParams, key: string,
) {
  await readCase(client, actor, id);
  const args = [...query];
  const cursor = query.get('before');
  if (args.length !== 1 || !cursor) throw new ApiError(400, 'invalid_query');
  return eventPage(client, actor, id, key, cursor);
}
