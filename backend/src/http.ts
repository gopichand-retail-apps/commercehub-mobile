import type { IncomingMessage } from 'node:http';
import { ApiError } from './contracts.ts';

export function oneHeader(req: IncomingMessage, name: string) {
  const values = req.headersDistinct[name];
  if (values && values.length !== 1) throw new ApiError(400, 'duplicate_header');
  return values?.[0];
}

export function validateRequest(req: IncomingMessage, origin: URL) {
  const host = oneHeader(req, 'host');
  if (host !== origin.host || oneHeader(req, 'origin') !== undefined ||
      oneHeader(req, 'sec-fetch-site') !== undefined) {
    throw new ApiError(403, origin.protocol === 'http:' ? 'local_client_required' : 'native_client_required');
  }
  if (!req.url?.startsWith('/') || req.url.startsWith('//') || req.url.includes('\\') || req.url.length > 2048) {
    throw new ApiError(400, 'invalid_target');
  }
  return new URL(req.url, origin);
}

export async function readBody(req: IncomingMessage) {
  const type = oneHeader(req, 'content-type');
  if (!type || !/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(type) || req.headers['content-encoding']) {
    throw new ApiError(415, 'json_required');
  }
  const max = 4096;
  if (Number(req.headers['content-length'] ?? 0) > max) throw new ApiError(413, 'body_too_large');
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    size += chunk.length;
    if (size > max) throw new ApiError(413, 'body_too_large');
    chunks.push(chunk);
  }
  try {
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks))) as unknown;
  } catch {
    throw new ApiError(400, 'invalid_json');
  }
}

export function admission(periodMs: number, max: number) {
  let reset = 0;
  let count = 0;
  return () => {
    const now = Date.now();
    if (now >= reset) {
      reset = now + periodMs;
      count = 0;
    }
    if (count >= max) throw new ApiError(429, 'try_later');
    count++;
  };
}
