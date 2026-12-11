import { randomUUID } from 'node:crypto';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { transaction } from '../db.ts';
import {
  body,
  code as readCode,
  email as readEmail,
  HttpError,
  requireUser,
  str,
  type Deps,
} from '../http.ts';
import {
  dummyPasswordHash,
  hashPassword,
  maxPasswordLength,
  minPasswordLength,
  verifyPassword,
} from '../auth/passwords.ts';
import { consumeCode, createSession, issueCode, sha256, type CodePurpose } from '../auth/tokens.ts';

type UserRow = { id: string; email: string; password_hash: string; email_verified_at: Date | null };

// Tight per-IP limits on the routes that check passwords or codes.
const strict = { config: { rateLimit: { max: 10, timeWindow: '1 minute' } } };

export function authRoutes(app: FastifyInstance, deps: Deps) {
  const { db, config, mailer } = deps;
  const sessionOptions = (request: FastifyRequest) => ({
    secret: config.jwtSecret,
    accessTtlSeconds: config.accessTokenTtlSeconds,
    refreshTtlDays: config.refreshTokenTtlDays,
    userAgent: request.headers['user-agent'],
  });

  const findUser = async (email: string) =>
    (
      await db.query<UserRow>(
        'select id, email, password_hash, email_verified_at from users where lower(email) = $1',
        [email],
      )
    ).rows[0];

  const password = (source: Record<string, unknown>) => {
    const value = str(source, 'password', maxPasswordLength);
    if (value.length < minPasswordLength) {
      throw new HttpError(400, 'weak_password', `Use a password with at least ${minPasswordLength} characters.`);
    }
    return value;
  };

  const sendCode = async (user: { id: string; email: string }, purpose: CodePurpose) => {
    if (!mailer) return;
    const code = await issueCode(db, user.id, purpose);
    try {
      await mailer.sendCode(user.email, purpose, code);
    } catch (error) {
      app.log.error({ err: error }, 'could not send email code');
      throw new HttpError(502, 'mail_failed', 'The email could not be sent. Try again in a minute.');
    }
  };

  // Create an account. Without email configured the account is verified at
  // once; otherwise a 6-digit code is emailed and verify-email completes it.
  app.post('/v1/auth/signup', strict, async (request, reply) => {
    const input = body(request);
    const email = readEmail(input);
    const pass = password(input);
    const displayName = str(input, 'display_name', 80).trim();

    const existing = await findUser(email);
    if (existing?.email_verified_at) {
      throw new HttpError(409, 'email_taken', 'An account with this email already exists. Sign in instead.');
    }
    const passwordHash = await hashPassword(pass);
    const user = await transaction(db, async (client) => {
      if (existing) {
        // Unverified earlier attempt: take over with the new password. If
        // email has since been switched off, the account counts as verified.
        const updated = (
          await client.query<UserRow>(
            `update users set password_hash = $2, updated_at = now(),
               email_verified_at = case when $3 then now() else email_verified_at end
             where id = $1 returning id, email, password_hash, email_verified_at`,
            [existing.id, passwordHash, !mailer],
          )
        ).rows[0];
        await client.query('update profiles set display_name = $2, updated_at = now() where user_id = $1', [
          existing.id,
          displayName,
        ]);
        return updated;
      }
      const row = (
        await client.query<UserRow>(
          `insert into users (id, email, password_hash, email_verified_at)
           values ($1, $2, $3, case when $4 then now() end)
           returning id, email, password_hash, email_verified_at`,
          [randomUUID(), email, passwordHash, !mailer],
        )
      ).rows[0];
      await client.query('insert into profiles (user_id, display_name) values ($1, $2)', [row.id, displayName]);
      return row;
    });

    if (!mailer) {
      return reply.status(201).send({
        status: 'signed_in',
        session: await createSession(db, user, sessionOptions(request)),
      });
    }
    await sendCode(user, 'verify_email');
    return reply.status(201).send({ status: 'verification_required', email: user.email });
  });

  app.post('/v1/auth/login', strict, async (request) => {
    const input = body(request);
    const email = readEmail(input);
    const pass = str(input, 'password', maxPasswordLength);
    const user = await findUser(email);
    const ok = await verifyPassword(pass, user?.password_hash ?? dummyPasswordHash);
    if (!user || !ok) throw new HttpError(401, 'invalid_credentials', 'Wrong email or password.');
    if (!user.email_verified_at && mailer) {
      await sendCode(user, 'verify_email');
      throw new HttpError(403, 'email_not_verified', 'Confirm your email first. We sent you a new code.');
    }
    return { session: await createSession(db, user, sessionOptions(request)) };
  });

  app.post('/v1/auth/verify-email', strict, async (request) => {
    const input = body(request);
    const email = readEmail(input);
    const code = readCode(input);
    const user = await findUser(email);
    if (!user) throw new HttpError(400, 'invalid_code', 'That code is wrong or has expired.');
    if (user.email_verified_at) throw new HttpError(409, 'already_verified', 'This email is already confirmed. Sign in.');
    const session = await transaction(db, async (client) => {
      if (!(await consumeCode(client, user.id, 'verify_email', code))) return null;
      const verified = (
        await client.query<UserRow>(
          `update users set email_verified_at = now(), updated_at = now() where id = $1
           returning id, email, password_hash, email_verified_at`,
          [user.id],
        )
      ).rows[0];
      return createSession(client, verified, sessionOptions(request));
    });
    if (!session) throw new HttpError(400, 'invalid_code', 'That code is wrong or has expired.');
    return { session };
  });

  // Always answers 202 so the response doesn't reveal which emails exist.
  app.post('/v1/auth/resend-code', strict, async (request, reply) => {
    const email = readEmail(body(request));
    const user = await findUser(email);
    if (user && !user.email_verified_at) await sendCode(user, 'verify_email');
    return reply.status(202).send({ status: 'sent_if_account_exists' });
  });

  app.post('/v1/auth/password/forgot', strict, async (request, reply) => {
    if (!mailer) {
      throw new HttpError(503, 'mail_unavailable', 'Password reset is not available yet. Contact support.');
    }
    const email = readEmail(body(request));
    const user = await findUser(email);
    if (user) await sendCode(user, 'reset_password');
    return reply.status(202).send({ status: 'sent_if_account_exists' });
  });

  // Sets a new password, signs out every other device and signs this one in.
  app.post('/v1/auth/password/reset', strict, async (request) => {
    const input = body(request);
    const email = readEmail(input);
    const code = readCode(input);
    const pass = password(input);
    const user = await findUser(email);
    if (!user) throw new HttpError(400, 'invalid_code', 'That code is wrong or has expired.');
    const passwordHash = await hashPassword(pass);
    const session = await transaction(db, async (client) => {
      if (!(await consumeCode(client, user.id, 'reset_password', code))) return null;
      // Receiving the code by email also proves the address.
      const updated = (
        await client.query<UserRow>(
          `update users set password_hash = $2, email_verified_at = coalesce(email_verified_at, now()),
             updated_at = now() where id = $1
           returning id, email, password_hash, email_verified_at`,
          [user.id, passwordHash],
        )
      ).rows[0];
      await client.query('delete from sessions where user_id = $1', [user.id]);
      return createSession(client, updated, sessionOptions(request));
    });
    if (!session) throw new HttpError(400, 'invalid_code', 'That code is wrong or has expired.');
    return { session };
  });

  // Swaps a refresh token for a new pair. Each refresh token works once.
  app.post('/v1/auth/refresh', async (request) => {
    const token = str(body(request), 'refresh_token', 200);
    const session = await transaction(db, async (client) => {
      const row = (
        await client.query<UserRow & { session_id: string }>(
          `delete from sessions s using users u
            where s.token_hash = $1 and s.user_id = u.id and s.expires_at > now()
          returning s.id as session_id, u.id, u.email, u.password_hash, u.email_verified_at`,
          [sha256(token)],
        )
      ).rows[0];
      return row ? createSession(client, row, sessionOptions(request)) : null;
    });
    if (!session) throw new HttpError(401, 'invalid_refresh_token', 'Your session has expired. Sign in again.');
    return { session };
  });

  app.post('/v1/auth/logout', async (request, reply) => {
    const token = str(body(request), 'refresh_token', 200);
    await db.query('delete from sessions where token_hash = $1', [sha256(token)]);
    return reply.status(204).send();
  });

  // Changes the password of the signed-in user; other devices are signed out.
  app.post('/v1/auth/password/change', strict, async (request) => {
    const userId = await requireUser(request, deps);
    const input = body(request);
    const current = str(input, 'current_password', maxPasswordLength);
    const next = password(input);
    const user = (
      await db.query<UserRow>('select id, email, password_hash, email_verified_at from users where id = $1', [userId])
    ).rows[0];
    if (!user || !(await verifyPassword(current, user.password_hash))) {
      throw new HttpError(401, 'invalid_credentials', 'Your current password is wrong.');
    }
    const passwordHash = await hashPassword(next);
    const session = await transaction(db, async (client) => {
      await client.query('update users set password_hash = $2, updated_at = now() where id = $1', [userId, passwordHash]);
      await client.query('delete from sessions where user_id = $1', [userId]);
      return createSession(client, user, sessionOptions(request));
    });
    return { session };
  });

  app.get('/v1/auth/user', async (request) => {
    const userId = await requireUser(request, deps);
    const user = (
      await db.query<UserRow>('select id, email, password_hash, email_verified_at from users where id = $1', [userId])
    ).rows[0];
    if (!user) throw new HttpError(401, 'unauthorized', 'Sign in required.');
    return { user: { id: user.id, email: user.email, email_verified: user.email_verified_at !== null } };
  });
}
