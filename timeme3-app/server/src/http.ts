import type { FastifyReply, FastifyRequest } from 'fastify';
import type { Config } from './config.ts';
import type { Db } from './db.ts';
import type { Mailer } from './mail.ts';
import { verifyAccessToken } from './auth/tokens.ts';

/** Everything route handlers need. */
export type Deps = {
  config: Config;
  db: Db;
  mailer?: Mailer;
};

/** An error with an HTTP status and a stable machine-readable code. */
export class HttpError extends Error {
  readonly status: number;
  readonly code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export const badRequest = (message: string) => new HttpError(400, 'invalid_request', message);

/** Resolves the signed-in user's id from the Authorization header, or throws 401. */
export async function requireUser(request: FastifyRequest, deps: Deps): Promise<string> {
  const header = request.headers.authorization ?? '';
  const token = header.startsWith('Bearer ') ? header.slice('Bearer '.length).trim() : '';
  const userId = token ? await verifyAccessToken(token, deps.config.jwtSecret) : null;
  if (!userId) throw new HttpError(401, 'unauthorized', 'Sign in required.');
  return userId;
}

export function sendError(reply: FastifyReply, error: HttpError) {
  return reply.status(error.status).send({ error: error.code, message: error.message });
}

// --- small input readers: request bodies are untrusted JSON ---

export function body(request: FastifyRequest): Record<string, unknown> {
  const value = request.body;
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    throw badRequest('Expected a JSON object.');
  }
  return value as Record<string, unknown>;
}

export function str(source: Record<string, unknown>, key: string, max = 500): string {
  const value = source[key];
  if (typeof value !== 'string' || value.length > max) throw badRequest(`"${key}" must be text.`);
  return value;
}

export function email(source: Record<string, unknown>): string {
  const value = str(source, 'email', 254).trim().toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)) throw badRequest('Enter a valid email address.');
  return value;
}

export function code(source: Record<string, unknown>): string {
  const value = str(source, 'code', 20).replace(/\s/g, '');
  if (!/^\d{6}$/.test(value)) throw badRequest('Enter the 6-digit code from the email.');
  return value;
}

export function num(source: Record<string, unknown>, key: string, min: number, max: number): number {
  const value = source[key];
  if (typeof value !== 'number' || !Number.isFinite(value) || value < min || value > max) {
    throw badRequest(`"${key}" must be a number between ${min} and ${max}.`);
  }
  return value;
}

export function bool(source: Record<string, unknown>, key: string): boolean {
  const value = source[key];
  if (typeof value !== 'boolean') throw badRequest(`"${key}" must be true or false.`);
  return value;
}

export function isObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}
