import { ApiError, boundedText, object, priorities, uuid } from './contracts.ts';

export type CaseStatus = 'open' | 'assigned' | 'inProgress' | 'resolved';
const outcomes = ['solved', 'workaround', 'referred'] as const;
export type Outcome = typeof outcomes[number];

export type CaseAction =
  | { action: 'claim' | 'start'; expectedCaseRevision: number }
  | { action: 'assign'; expectedCaseRevision: number; assigneeId: string }
  | { action: 'resolve'; expectedCaseRevision: number; outcome: Outcome; reason: string }
  | { action: 'reopen'; expectedCaseRevision: number; reason: string }
  | { action: 'setPriority'; expectedCaseRevision: number; priority: string };

function expectedRevision(value: unknown) {
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 1 || value >= 2_147_483_647) {
    throw new ApiError(422, 'invalid_revision');
  }
  return value;
}

function meaningfulReason(value: unknown) {
  const result = boundedText(value, 8, 240);
  if (result === null) throw new ApiError(422, 'invalid_reason');
  return result;
}

export function actionInput(input: unknown): CaseAction {
  const base = object(input, ['action', 'expectedCaseRevision', 'assigneeId', 'outcome', 'reason', 'priority']);
  const expectedCaseRevision = expectedRevision(base.expectedCaseRevision);
  const common = ['action', 'expectedCaseRevision'];
  const check = (...extras: string[]) => object(input, [...common, ...extras]);
  switch (base.action) {
    case 'claim':
    case 'start':
      check();
      return { action: base.action, expectedCaseRevision };
    case 'assign':
      check('assigneeId');
      if (typeof base.assigneeId !== 'string' || !uuid.test(base.assigneeId)) {
        throw new ApiError(422, 'invalid_assignee');
      }
      return { action: 'assign', expectedCaseRevision, assigneeId: base.assigneeId };
    case 'resolve': {
      check('outcome', 'reason');
      const outcome = outcomes.find(value => value === base.outcome);
      if (!outcome) throw new ApiError(422, 'invalid_outcome');
      return { action: 'resolve', expectedCaseRevision, outcome, reason: meaningfulReason(base.reason) };
    }
    case 'reopen':
      check('reason');
      return { action: 'reopen', expectedCaseRevision, reason: meaningfulReason(base.reason) };
    case 'setPriority': {
      check('priority');
      const priority = priorities.find(value => value === base.priority);
      if (!priority) throw new ApiError(422, 'invalid_priority');
      return { action: 'setPriority', expectedCaseRevision, priority };
    }
    default:
      throw new ApiError(422, 'invalid_action');
  }
}

export function messageInput(input: unknown) {
  const { clientMessageId, visibility, plainText: text, expectedCaseRevision, correctsMessageId } =
    object(input, ['clientMessageId', 'visibility', 'plainText', 'expectedCaseRevision', 'correctsMessageId']);
  const plainText = typeof text === 'string' ? text.trim().replace(/\r\n/g, '\n') : '';
  if (typeof clientMessageId !== 'string' || !uuid.test(clientMessageId)) {
    throw new ApiError(422, 'invalid_operation_id');
  }
  if (visibility !== 'internal' && visibility !== 'public') throw new ApiError(422, 'invalid_visibility');
  if (correctsMessageId !== undefined &&
      (typeof correctsMessageId !== 'string' || !uuid.test(correctsMessageId))) {
    throw new ApiError(422, 'invalid_correction');
  }
  if (plainText.length < 1 || plainText.length > 1600 || [...plainText].length > 800 ||
      /[\u0000-\u0008\u000b-\u001f\u007f\ud800-\udfff]/u.test(plainText)) {
    throw new ApiError(422, 'invalid_message');
  }
  return { clientMessageId, visibility, plainText, expectedCaseRevision: expectedRevision(expectedCaseRevision),
    ...(correctsMessageId === undefined ? {} : { correctsMessageId }) };
}

export function threadQuery(query: URLSearchParams) {
  const keys = [...query.keys()];
  if (new Set(keys).size !== keys.length || keys.some(key => !['limit', 'after', 'before', 'latest'].includes(key))) {
    throw new ApiError(400, 'invalid_query');
  }
  const limit = query.get('limit') ?? '25';
  if (!/^(?:[1-9]|[1-4][0-9]|50)$/.test(limit)) throw new ApiError(400, 'invalid_query');
  const after = query.get('after');
  const before = query.get('before');
  const latest = query.get('latest');
  if ((latest !== null && latest !== 'true') ||
      [after, before, latest].filter(value => value !== null).length > 1) {
    throw new ApiError(400, 'invalid_query');
  }
  return { limit: Number(limit), cursor: after ?? before, backwards: before !== null || latest !== null };
}
