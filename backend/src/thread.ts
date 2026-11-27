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
  const { limit, cursor } = threadQuery(query);
  const item = await readCase(client, actor, id);
  const binding = ['staff-thread', actor.businessId, actor.siteId, actor.id, id];
  const after = cursor === null ? 0 : decodeCursor<{ sequence: number }>(key, binding, cursor).sequence;
  const result = await client.query<Message>(
    'SELECT id, sequence, sender_id AS "senderId", (SELECT username FROM sf.accounts WHERE id = m.sender_id)' +
      ' AS "senderName", visibility, plain_text AS "plainText", committed_at AS "committedAt",' +
      ' corrects_message_id AS "correctsMessageId", (SELECT sequence FROM sf.case_messages WHERE id = m.corrects_message_id)' +
      ' AS "correctsSequence"' +
      ' FROM sf.case_messages m WHERE ' + byScope + ' AND case_id = $3 AND sequence > $4' +
      ' ORDER BY sequence LIMIT $5',
    [actor.businessId, actor.siteId, id, after, limit + 1],
  );
  const items = result.rows.slice(0, limit);
  return {
    items, nextCursor: encodeCursor(key, binding, { sequence: items.at(-1)?.sequence ?? after }),
    hasMore: result.rows.length > limit, caseRevision: item.revision,
  };
}
