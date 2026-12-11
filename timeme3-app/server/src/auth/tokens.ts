import { createHash, randomBytes, randomInt, randomUUID, timingSafeEqual } from 'node:crypto';
import { jwtVerify, SignJWT } from 'jose';
import type { Queryable } from '../db.ts';

const issuer = 'timeme-api';
const audience = 'timeme-app';

export function sha256(value: string): string {
  return createHash('sha256').update(value).digest('base64url');
}

export async function signAccessToken(
  userId: string,
  secret: Uint8Array,
  ttlSeconds: number,
): Promise<string> {
  return new SignJWT({})
    .setProtectedHeader({ alg: 'HS256', typ: 'JWT' })
    .setSubject(userId)
    .setIssuer(issuer)
    .setAudience(audience)
    .setIssuedAt()
    .setExpirationTime(`${ttlSeconds}s`)
    .sign(secret);
}

/** Returns the user id in a valid access token, or null. */
export async function verifyAccessToken(token: string, secret: Uint8Array): Promise<string | null> {
  try {
    const { payload } = await jwtVerify(token, secret, {
      issuer,
      audience,
      algorithms: ['HS256'],
    });
    return typeof payload.sub === 'string' ? payload.sub : null;
  } catch {
    return null;
  }
}

export type Session = {
  access_token: string;
  refresh_token: string;
  expires_in: number;
  user: { id: string; email: string; email_verified: boolean };
};

export type SessionOptions = {
  secret: Uint8Array;
  accessTtlSeconds: number;
  refreshTtlDays: number;
  userAgent?: string;
};

/** Creates a refresh-token row and returns a new access/refresh token pair. */
export async function createSession(
  db: Queryable,
  user: { id: string; email: string; email_verified_at: Date | null },
  options: SessionOptions,
): Promise<Session> {
  const refreshToken = randomBytes(32).toString('base64url');
  await db.query(
    `insert into sessions (id, user_id, token_hash, user_agent, expires_at)
     values ($1, $2, $3, $4, now() + make_interval(days => $5))`,
    [randomUUID(), user.id, sha256(refreshToken), options.userAgent?.slice(0, 300) ?? null, options.refreshTtlDays],
  );
  return {
    access_token: await signAccessToken(user.id, options.secret, options.accessTtlSeconds),
    refresh_token: refreshToken,
    expires_in: options.accessTtlSeconds,
    user: { id: user.id, email: user.email, email_verified: user.email_verified_at !== null },
  };
}

// --- one-time email codes ---

export const codeTtlMinutes = 15;
export const maxCodeAttempts = 5;

export type CodePurpose = 'verify_email' | 'reset_password';

/** Stores a fresh 6-digit code for [purpose], replacing any earlier one. */
export async function issueCode(db: Queryable, userId: string, purpose: CodePurpose): Promise<string> {
  const code = randomInt(0, 1_000_000).toString().padStart(6, '0');
  await db.query(
    `insert into auth_codes (user_id, purpose, code_hash, attempts, expires_at)
     values ($1, $2, $3, 0, now() + make_interval(mins => $4))
     on conflict (user_id, purpose) do update
       set code_hash = excluded.code_hash, attempts = 0,
           expires_at = excluded.expires_at, created_at = now()`,
    [userId, purpose, sha256(`${userId}:${code}`), codeTtlMinutes],
  );
  return code;
}

/**
 * Checks [code] and deletes it when it matches. Wrong guesses count against
 * the code; after [maxCodeAttempts] it is discarded.
 */
export async function consumeCode(
  db: Queryable,
  userId: string,
  purpose: CodePurpose,
  code: string,
): Promise<boolean> {
  const row = (
    await db.query<{ code_hash: string; attempts: number; expired: boolean }>(
      `select code_hash, attempts, expires_at < now() as expired
         from auth_codes where user_id = $1 and purpose = $2 for update`,
      [userId, purpose],
    )
  ).rows[0];
  if (!row) return false;
  if (row.expired || row.attempts >= maxCodeAttempts) {
    await db.query('delete from auth_codes where user_id = $1 and purpose = $2', [userId, purpose]);
    return false;
  }
  const expected = Buffer.from(row.code_hash);
  const actual = Buffer.from(sha256(`${userId}:${code}`));
  if (expected.length === actual.length && timingSafeEqual(expected, actual)) {
    await db.query('delete from auth_codes where user_id = $1 and purpose = $2', [userId, purpose]);
    return true;
  }
  await db.query(
    'update auth_codes set attempts = attempts + 1 where user_id = $1 and purpose = $2',
    [userId, purpose],
  );
  return false;
}
