export class ApiError extends Error {
  readonly status: number;
  readonly code: string;
  readonly fields: Record<string, string> | undefined;
  constructor(status: number, code: string, fields?: Record<string, string>) {
    super(code);
    this.status = status;
    this.code = code;
    this.fields = fields;
  }
}

export const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
export const usernamePattern = /^[a-z0-9][a-z0-9._-]{2,39}$/;
const controls = /[\u0000-\u001f\u007f]/u;
const categories = ['order', 'product', 'account', 'other'];
export const priorities = ['low', 'normal', 'high', 'urgent'] as const;

export function boundedText(value: unknown, min: number, max: number): string | null {
  if (typeof value !== 'string' || controls.test(value) ||
      /[\ud800-\udfff]/u.test(value) || value.length > max * 2) return null;
  const trimmed = value.trim();
  const length = [...trimmed].length;
  return length >= min && length <= max ? trimmed : null;
}

export function object(input: unknown, keys: string[]): Record<string, unknown> {
  if (typeof input !== 'object' || input === null || Array.isArray(input) ||
      Object.keys(input).some(key => !keys.includes(key))) throw new ApiError(400, 'invalid_body');
  return Object.fromEntries(Object.entries(input));
}

export function credentials(input: unknown) {
  const body = object(input, ['username', 'password']);
  const username = typeof body.username === 'string' ? body.username.trim().toLowerCase() : '';
  const password = typeof body.password === 'string' ? body.password : '';
  if (!usernamePattern.test(username) || password.length < 12 || password.length > 128) {
    throw new ApiError(400, 'invalid_credentials_input');
  }
  return { username, password };
}

export function createInput(input: unknown) {
  const body = object(input, ['subject', 'category', 'priority', 'orderReference']);
  const subject = boundedText(body.subject, 5, 120);
  const category = enumValue(body.category, categories);
  const priority = enumValue(body.priority, priorities);
  const rawReference = body.orderReference;
  const orderReference = rawReference === undefined ? null : boundedText(rawReference, 1, 64);
  const fields: Record<string, string> = {};
  if (!subject) fields.subject = 'invalid_subject';
  if (!category) fields.category = 'invalid_category';
  if (!priority) fields.priority = 'invalid_priority';
  if (rawReference !== undefined && !orderReference) fields.orderReference = 'invalid_reference';
  if (!subject || !category || !priority || Object.keys(fields).length) {
    throw new ApiError(422, 'invalid_case', fields);
  }
  return { subject, category, priority, orderReference };
}

function enumValue(value: unknown, options: readonly string[]) {
  return typeof value === 'string' && options.includes(value) ? value : null;
}

export function listInput(query: URLSearchParams) {
  const keys = [...query.keys()];
  if (new Set(keys).size !== keys.length ||
      keys.some(key => !['q', 'priority', 'limit', 'cursor', 'status', 'assignment'].includes(key))) {
    throw new ApiError(400, 'invalid_query');
  }
  const rawSearch = query.get('q');
  const rawPriority = query.get('priority');
  const search = rawSearch === null ? '' : boundedText(rawSearch, 1, 80);
  const priority = rawPriority === null ? '' : enumValue(rawPriority, priorities);
  const limit = query.get('limit') ?? '25';
  const status = query.get('status');
  const assignment = query.get('assignment');
  if (search === null || priority === null || !/^(?:[1-9]|[1-4][0-9]|50)$/.test(limit) ||
      (status !== null && !['open', 'assigned', 'inProgress', 'resolved'].includes(status)) ||
      (assignment !== null && assignment !== 'mine' && assignment !== 'unassigned')) {
    throw new ApiError(400, 'invalid_query');
  }
  return { search, priority, limit: Number(limit), cursor: query.get('cursor'),
    ...(status === null ? {} : { status }), ...(assignment === null ? {} : { assignment }) };
}
