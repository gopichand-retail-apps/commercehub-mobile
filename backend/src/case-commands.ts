import { randomUUID } from 'node:crypto';
import type { PoolClient } from 'pg';
import { ApiError, boundedText, uuid } from './contracts.ts';
import { accountLock, digest, requireAgent } from './identity.ts';
import type { Principal } from './identity.ts';
import { byScope, caseProjection, readCase } from './cases.ts';
import type { Case } from './cases.ts';
import { decodeCursor, encodeCursor } from './cursor.ts';
import { actionInput, messageInput } from './work-contracts.ts';
import type { CaseAction, CaseStatus } from './work-contracts.ts';

type CommandContext = { actor: Principal; caseId: string; operationId: string; expectedCaseRevision: number };
type Event = { kind: string; details: object };
const timestampUpdate = "GREATEST(updated_at + interval '1 millisecond', clock_timestamp()::timestamptz(3))";

function commandScope({ actor, caseId, operationId }: CommandContext) {
  return [actor.businessId, actor.siteId, caseId, actor.id, operationId];
}

async function persistCommand<T>(client: PoolClient, context: CommandContext, fingerprint: string,
  run: (item: Awaited<ReturnType<typeof readCase>>) => Promise<{ response: T; event: Event; revision: number }>) {
  const item = await readCase(client, context.actor, context.caseId, 'write');
  const scope = commandScope(context);
  const received = (await client.query<{ fingerprint: string; response: T }>(
    'SELECT fingerprint, response FROM sf.case_work_receipts WHERE ' + byScope +
      ' AND case_id = $3 AND actor_id = $4 AND operation_id = $5', scope,
  )).rows[0];
  if (received) {
    if (received.fingerprint !== fingerprint) throw new ApiError(409, 'operation_conflict');
    return { response: received.response, replay: true };
  }
  if (item.revision !== context.expectedCaseRevision) throw new ApiError(409, 'stale_revision');
  const { response, event, revision } = await run(item);
  await client.query(
    'INSERT INTO sf.case_events (business_id, site_id, case_id, actor_id, revision, kind, details) ' +
      'VALUES ($1, $2, $3, $4, $5, $6, $7)', [...scope.slice(0, 4), revision, event.kind, event.details],
  );
  await client.query(
    'INSERT INTO sf.case_work_receipts (business_id, site_id, case_id, actor_id, operation_id, fingerprint, response) ' +
      'VALUES ($1, $2, $3, $4, $5, $6, $7)', [...scope, fingerprint, JSON.stringify(response)],
  );
  return { response, replay: false };
}

function requireSupervisor(actor: Principal) {
  if (actor.role !== 'supervisor') throw new ApiError(403, 'supervisor_required');
}

type StaffRow = { id: string; username: string };
const rosterPageSize = 50;

export async function siteAgents(client: PoolClient, actor: Principal, query: URLSearchParams, key: string) {
  requireSupervisor(actor);
  const keys = [...query.keys()];
  const search = boundedText(query.get('q') ?? '', 0, 40)?.toLowerCase();
  if (search === undefined || new Set(keys).size !== keys.length ||
      keys.some(name => name !== 'q' && name !== 'cursor')) {
    throw new ApiError(400, 'invalid_query');
  }
  const binding = ['site-roster', actor.businessId, actor.siteId, actor.id, search];
  const cursor = query.get('cursor');
  const after = cursor === null ? null : decodeCursor<StaffRow>(key, binding, cursor);
  const { rows } = await client.query<StaffRow>(`
    SELECT id, username FROM sf.accounts WHERE ${byScope}
      AND enabled AND role IN ('agent', 'supervisor')
      AND strpos(username, $3) > 0
      AND ($4::text IS NULL OR (username, id) > ($4, $5::uuid))
    ORDER BY username, id LIMIT $6`,
    [actor.businessId, actor.siteId, search, after?.username ?? null, after?.id ?? null, rosterPageSize + 1],
  );
  const items = rows.slice(0, rosterPageSize);
  const last = items.at(-1);
  return {
    items,
    nextCursor: last && rows.length > rosterPageSize ? encodeCursor(key, binding, last) : null,
  };
}

function transition(actor: Principal, item: Case, input: CaseAction) {
  let status = item.status;
  let assigneeId = item.assigneeId;
  let priority = item.priority;
  let event: Event;
  const reject = () => { throw new ApiError(409, 'invalid_transition'); };
  const canWorkAssigned = () => {
    if (item.assigneeId !== actor.id && actor.role !== 'supervisor') {
      throw new ApiError(403, 'assigned_agent_required');
    }
  };
  switch (input.action) {
    case 'claim':
      if (item.status !== 'open') reject();
      [status, assigneeId, event] = ['assigned', actor.id, { kind: 'claimed', details: {} }];
      break;
    case 'assign':
      requireSupervisor(actor);
      if (item.status === 'resolved' || item.assigneeId === input.assigneeId) reject();
      [status, assigneeId, event] = [item.status === 'open' ? 'assigned' : item.status,
        input.assigneeId, { kind: 'assigned', details: {} }];
      break;
    case 'start':
      if (item.status !== 'assigned') reject();
      canWorkAssigned();
      [status, event] = ['inProgress', { kind: 'started', details: {} }];
      break;
    case 'resolve':
      if (item.status !== 'inProgress') reject();
      canWorkAssigned();
      [status, event] = ['resolved', { kind: 'resolved', details: { outcome: input.outcome, reason: input.reason } }];
      break;
    case 'reopen':
      requireSupervisor(actor);
      if (item.status !== 'resolved') reject();
      [status, assigneeId, event] = ['open', null, { kind: 'reopened', details: { reason: input.reason } }];
      break;
    case 'setPriority':
      requireSupervisor(actor);
      if (item.priority === input.priority) reject();
      [priority, event] = [input.priority, { kind: 'prioritized', details: {} }];
      break;
  }
  const before = { status: item.status, assigneeId: item.assigneeId, priority: item.priority };
  const after = { status, assigneeId, priority };
  return { status, assigneeId, priority, event: { ...event, details: { ...event.details, before, after } } };
}

async function verifyAssignee(client: PoolClient, actor: Principal, id: string) {
  await accountLock(client, id, true);
  const allowed = await client.query(
    'SELECT id FROM sf.accounts WHERE ' + byScope + " AND id = $3 AND enabled AND role IN ('agent', 'supervisor')",
    [actor.businessId, actor.siteId, id],
  );
  if (allowed.rowCount !== 1) throw new ApiError(422, 'invalid_assignee');
}

export async function changeCase(client: PoolClient, actor: Principal, caseId: string,
  operationId: string | undefined, body: unknown) {
  requireAgent(actor);
  if (!operationId || !uuid.test(operationId)) throw new ApiError(400, 'invalid_operation_id');
  const input = actionInput(body);
  if (input.action === 'assign' || input.action === 'reopen' || input.action === 'setPriority') {
    requireSupervisor(actor);
  }
  const context = { actor, caseId, operationId, expectedCaseRevision: input.expectedCaseRevision };
  return persistCommand(client, context, digest(JSON.stringify(['action', input])), async item => {
    const next = transition(actor, item, input);
    if (input.action === 'assign') await verifyAssignee(client, actor, input.assigneeId);
    const response = await updateCase(client, context, next);
    return { response, event: next.event, revision: response.revision };
  });
}

async function updateCase(client: PoolClient, context: CommandContext,
  next: { status: CaseStatus; assigneeId: string | null; priority: string }) {
  const updated = await client.query<Case>(
    'UPDATE sf.cases SET status = $4, assignee_id = $5, priority = $6, revision = revision + 1, updated_at = ' +
      timestampUpdate + ' WHERE ' + byScope + ' AND id = $3 RETURNING ' + caseProjection,
    [...commandScope(context).slice(0, 3), next.status, next.assigneeId, next.priority],
  );
  const item = updated.rows[0];
  if (!item) throw new Error('Scoped case update failed');
  return item;
}

export async function appendMessage(client: PoolClient, actor: Principal, caseId: string, body: unknown) {
  requireAgent(actor);
  const input = messageInput(body);
  const context = { actor, caseId, operationId: input.clientMessageId, expectedCaseRevision: input.expectedCaseRevision };
  return persistCommand(client, context, digest(JSON.stringify(['message', input])), async item => {
    if (item.status === 'resolved') throw new ApiError(409, 'invalid_transition');
    await verifyCorrection(client, context, input);
    const sequence = item.messageSequence + 1;
    const published = input.visibility === 'public';
    const publicSequence = item.publicSequence + Number(published);
    const messageId = randomUUID();
    const scope = commandScope(context).slice(0, 4);
    const result = await client.query<{ committedAt: Date }>(
      'INSERT INTO sf.case_messages (business_id, site_id, case_id, sender_id, id, sequence, public_sequence, ' +
        'visibility, plain_text, corrects_message_id) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)' +
        ' RETURNING committed_at AS "committedAt"',
      [...scope, messageId, sequence, published ? publicSequence : null, input.visibility, input.plainText,
        input.correctsMessageId ?? null],
    );
    const committedAt = result.rows[0]?.committedAt;
    if (!committedAt) throw new Error('Message insert failed');
    await client.query('UPDATE sf.cases SET message_sequence = $4, public_sequence = $5, revision = revision + 1,' +
      ' updated_at = ' + timestampUpdate + ' WHERE ' + byScope + ' AND id = $3',
    [...scope.slice(0, 3), sequence, publicSequence]);
    const caseRevision = item.revision + 1;
    const metadata = { messageId, visibility: input.visibility,
      ...(input.correctsMessageId === undefined ? {} : { correctsMessageId: input.correctsMessageId }) };
    return { response: { ...metadata, sequence, committedAt, caseRevision },
      event: { kind: 'messageAdded', details: metadata }, revision: caseRevision };
  });
}

async function verifyCorrection(client: PoolClient, context: CommandContext, input: ReturnType<typeof messageInput>) {
  if (input.correctsMessageId === undefined) return;
  const { actor } = context;
  const target = (await client.query<{ sender_id: string }>(
    'SELECT sender_id FROM sf.case_messages WHERE ' + byScope +
      ' AND case_id = $3 AND id = $4 AND visibility = $5',
    [...commandScope(context).slice(0, 3), input.correctsMessageId, input.visibility],
  )).rows[0];
  if (!target) throw new ApiError(422, 'invalid_correction');
  if (target.sender_id !== actor.id && actor.role !== 'supervisor') {
    throw new ApiError(403, 'correction_author_required');
  }
}
