import type { PoolClient } from 'pg';
import { byScope, readCase } from './cases.ts';
import type { Principal } from './identity.ts';
import { decodeCursor, encodeCursor } from './cursor.ts';
import { threadQuery } from './work-contracts.ts';

type Message = {
  id: string; sequence: number; senderId: string; senderName: string;
  visibility: 'internal' | 'public'; plainText: string; committedAt: Date;
  correctsMessageId: string | null; correctsSequence: number | null;
};

export async function threadPage(client: PoolClient, actor: Principal, id: string, query: URLSearchParams, key: string) {
  const { limit, cursor, backwards } = threadQuery(query);
  const item = await readCase(client, actor, id);
  const binding = ['staff-thread', actor.businessId, actor.siteId, actor.id, id];
  const boundary = cursor === null
    ? null : decodeCursor<{ sequence: number }>(key, binding, cursor).sequence;
  const comparison = backwards ? '<' : '>';
  const order = backwards ? 'DESC' : 'ASC';
  const result = await client.query<Message>(
    'SELECT id, sequence, sender_id AS "senderId", (SELECT username FROM sf.accounts WHERE id = m.sender_id)' +
      ' AS "senderName", visibility, plain_text AS "plainText", committed_at AS "committedAt",' +
      ' corrects_message_id AS "correctsMessageId", (SELECT sequence FROM sf.case_messages WHERE id = m.corrects_message_id)' +
      ' AS "correctsSequence"' +
      ' FROM sf.case_messages m WHERE ' + byScope + ' AND case_id = $3' +
      ` AND ($4::integer IS NULL OR sequence ${comparison} $4) ORDER BY sequence ${order} LIMIT $5`,
    [actor.businessId, actor.siteId, id, boundary, limit],
  );
  const items = backwards ? result.rows.reverse() : result.rows;
  const first = items[0]?.sequence ?? 0;
  const last = items.at(-1)?.sequence ?? boundary ?? 0;
  const position = (sequence: number) => encodeCursor(key, binding, { sequence });
  return {
    items, nextCursor: position(last), previousCursor: first > 1 ? position(first) : null,
    hasMore: last < item.messageSequence, caseRevision: item.revision,
  };
}
