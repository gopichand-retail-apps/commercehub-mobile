import { createHmac, timingSafeEqual } from 'node:crypto';
import { ApiError } from './contracts.ts';

function signature(key: string, binding: readonly unknown[], body: string) {
  return createHmac('sha256', key).update(JSON.stringify([...binding, body])).digest();
}

export function encodeCursor(key: string, binding: readonly unknown[], value: object) {
  const body = Buffer.from(JSON.stringify(value)).toString('base64url');
  return body + '.' + signature(key, binding, body).toString('base64url');
}

export function decodeCursor<T>(key: string, binding: readonly unknown[], cursor: string): T {
  const [body, rawTag] = cursor.split('.');
  const bad = new ApiError(400, 'invalid_cursor');
  if (!body || !rawTag || !/^[\w-]{1,512}\.[\w-]{43}$/.test(cursor) ||
      !timingSafeEqual(signature(key, binding, body), Buffer.from(rawTag, 'base64url'))) throw bad;
  // Only cursors minted by this deployment in this scope are decoded.
  return JSON.parse(Buffer.from(body, 'base64url').toString('utf8')) as T;
}
