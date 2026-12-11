// End-to-end API tests against a real Postgres database.
// Set TEST_DATABASE_URL to a database whose name ends in "_test"; it is wiped
// first. Without it these tests are skipped.
import assert from 'node:assert/strict';
import { after, before, describe, test } from 'node:test';
import type { FastifyInstance } from 'fastify';
import { buildApp } from '../src/app.ts';
import type { CodePurpose } from '../src/auth/tokens.ts';
import type { Config } from '../src/config.ts';
import { createPool, type Db } from '../src/db.ts';
import type { Mailer } from '../src/mail.ts';
import { migrate } from '../src/migrate.ts';

const url = process.env.TEST_DATABASE_URL;
const skip = !url ? 'TEST_DATABASE_URL not set' : !new URL(url).pathname.endsWith('_test') ? 'database name must end in _test' : false;

const config: Config = {
  host: '127.0.0.1',
  port: 0,
  databaseUrl: url ?? '',
  jwtSecret: new TextEncoder().encode('test-secret-test-secret-test-secret-123'),
  accessTokenTtlSeconds: 900,
  refreshTokenTtlDays: 60,
  corsOrigins: [],
  trustProxy: '127.0.0.1',
  weatherAlerts: false,
};

/** Captures emailed codes instead of sending them. */
const sent: { to: string; purpose: CodePurpose; code: string }[] = [];
const mailer: Mailer = {
  async sendCode(to, purpose, code) {
    sent.push({ to, purpose, code });
  },
};
const lastCode = (to: string, purpose: CodePurpose) =>
  sent.filter((mail) => mail.to === to && mail.purpose === purpose).at(-1)?.code ?? '';

describe('TimeMe API', { skip }, () => {
  let db: Db;
  let app: FastifyInstance; // email verification on
  let noMailApp: FastifyInstance; // SMTP not configured

  before(async () => {
    db = createPool(url!);
    // Start clean. The public schema may belong to postgres, so drop only
    // the tables this role owns rather than the schema itself.
    await db.query(`do $$ declare t text; begin
      for t in select tablename from pg_tables
               where schemaname = 'public' and tableowner = current_user loop
        execute format('drop table if exists public.%I cascade', t);
      end loop; end $$`);
    await migrate(db, () => {});
    app = await buildApp({ config, db, mailer }, { logger: false });
    noMailApp = await buildApp({ config, db }, { logger: false });
  });

  after(async () => {
    await app?.close();
    await noMailApp?.close();
    await db?.end();
  });

  const call = (target: FastifyInstance, method: 'GET' | 'POST' | 'PUT' | 'DELETE', path: string, payload?: object, token?: string) =>
    target.inject({
      method,
      url: path,
      payload,
      headers: token ? { authorization: `Bearer ${token}` } : {},
    });

  const trip = (id: string, startAt: number) => ({
    id,
    startAt,
    endAt: startAt + 600_000,
    durationMs: 600_000,
    mode: 'walking',
    startLocation: { latitude: 6.45, longitude: 3.39 },
  });

  test('sign-up with email verification, then sync, export and delete', async () => {
    const email = 'ada@example.com';
    let res = await call(app, 'POST', '/v1/auth/signup', { email: 'Ada@Example.com', password: 'secret-pass', display_name: 'Ada' });
    assert.equal(res.statusCode, 201);
    assert.equal(res.json().status, 'verification_required');

    // Not verified yet: login is refused and a new code goes out.
    res = await call(app, 'POST', '/v1/auth/login', { email, password: 'secret-pass' });
    assert.equal(res.statusCode, 403);
    assert.equal(res.json().error, 'email_not_verified');

    res = await call(app, 'POST', '/v1/auth/verify-email', { email, code: '000000' === lastCode(email, 'verify_email') ? '111111' : '000000' });
    assert.equal(res.statusCode, 400);

    res = await call(app, 'POST', '/v1/auth/verify-email', { email, code: lastCode(email, 'verify_email') });
    assert.equal(res.statusCode, 200);
    let session = res.json().session;
    assert.equal(session.user.email, email);
    assert.equal(session.user.email_verified, true);

    // Same email can't sign up again once verified.
    res = await call(app, 'POST', '/v1/auth/signup', { email, password: 'another-pass', display_name: 'X' });
    assert.equal(res.statusCode, 409);

    res = await call(app, 'GET', '/v1/me/profile', undefined, session.access_token);
    assert.deepEqual(res.json().profile, { display_name: 'Ada', goal_minutes: 30 });

    res = await call(app, 'GET', '/v1/me/data', undefined, session.access_token);
    assert.equal(res.json().data, null);

    const settings = { weatherAlerts: true };
    res = await call(app, 'PUT', '/v1/me/data', {
      trips: [trip('a', 1_765_440_000_000), trip('b', 1_765_450_000_000), trip('a', 1)],
      settings,
      active_trip: null,
      selected_mode: 'okada',
    }, session.access_token);
    assert.equal(res.statusCode, 200);
    assert.equal(res.json().trips, 2);

    res = await call(app, 'GET', '/v1/me/data', undefined, session.access_token);
    let data = res.json().data;
    assert.deepEqual(data.trips.map((t: { id: string }) => t.id), ['b', 'a'], 'newest first');
    assert.equal(data.selected_mode, 'okada');
    assert.deepEqual(data.settings, settings);

    // A trip missing from the next upload is deleted.
    res = await call(app, 'PUT', '/v1/me/data', { trips: [trip('b', 1_765_450_000_000)], settings, selected_mode: 'okada' }, session.access_token);
    data = (await call(app, 'GET', '/v1/me/data', undefined, session.access_token)).json().data;
    assert.deepEqual(data.trips.map((t: { id: string }) => t.id), ['b']);

    res = await call(app, 'PUT', '/v1/me/data', { trips: [{ id: 'x' }], settings, selected_mode: 'okada' }, session.access_token);
    assert.equal(res.statusCode, 400);
    assert.match(res.json().message, /Trip 1/);

    res = await call(app, 'PUT', '/v1/me/weather-location', { enabled: true, latitude: 6.5, longitude: 3.4 }, session.access_token);
    assert.equal(res.statusCode, 200);
    res = await call(app, 'PUT', '/v1/me/push-devices', { token: 'device-token-1', platform: 'android' }, session.access_token);
    assert.equal(res.statusCode, 200);

    res = await call(app, 'GET', '/v1/me/export', undefined, session.access_token);
    const exported = res.json();
    assert.equal(exported.account.email, email);
    assert.equal(exported.trips.length, 1);
    assert.equal(exported.data.current_latitude, 6.5);
    assert.equal(exported.push_devices.length, 1);

    // Turning alerts off clears the stored location.
    await call(app, 'PUT', '/v1/me/weather-location', { enabled: false }, session.access_token);
    const cleared = (await call(app, 'GET', '/v1/me/export', undefined, session.access_token)).json();
    assert.equal(cleared.data.current_latitude, null);

    // Refresh tokens rotate: the old one stops working.
    res = await call(app, 'POST', '/v1/auth/refresh', { refresh_token: session.refresh_token });
    assert.equal(res.statusCode, 200);
    const old = session.refresh_token;
    session = res.json().session;
    res = await call(app, 'POST', '/v1/auth/refresh', { refresh_token: old });
    assert.equal(res.statusCode, 401);

    res = await call(app, 'DELETE', '/v1/me', undefined, session.access_token);
    assert.equal(res.statusCode, 200);
    const left = await db.query('select (select count(*) from users) + (select count(*) from trips) + (select count(*) from push_devices) + (select count(*) from sessions) as n');
    assert.equal(Number(left.rows[0].n), 0, 'delete removes every row of the account');
  });

  test('password reset by code signs out other devices', async () => {
    const email = 'bola@example.com';
    await call(noMailApp, 'POST', '/v1/auth/signup', { email, password: 'first-pass', display_name: 'Bola' });
    const first = (await call(app, 'POST', '/v1/auth/login', { email, password: 'first-pass' })).json().session;

    let res = await call(app, 'POST', '/v1/auth/password/forgot', { email });
    assert.equal(res.statusCode, 202);
    res = await call(app, 'POST', '/v1/auth/password/forgot', { email: 'nobody@example.com' });
    assert.equal(res.statusCode, 202, 'unknown emails get the same answer');

    res = await call(app, 'POST', '/v1/auth/password/reset', { email, code: lastCode(email, 'reset_password'), password: 'second-pass' });
    assert.equal(res.statusCode, 200);

    res = await call(app, 'POST', '/v1/auth/refresh', { refresh_token: first.refresh_token });
    assert.equal(res.statusCode, 401, 'old device is signed out');
    res = await call(app, 'POST', '/v1/auth/login', { email, password: 'first-pass' });
    assert.equal(res.statusCode, 401);
    res = await call(app, 'POST', '/v1/auth/login', { email, password: 'second-pass' });
    assert.equal(res.statusCode, 200);
  });

  test('codes stop working after five wrong guesses', async () => {
    const email = 'chidi@example.com';
    await call(app, 'POST', '/v1/auth/signup', { email, password: 'chidi-pass', display_name: 'Chidi' });
    const right = lastCode(email, 'verify_email');
    const wrong = right === '123456' ? '654321' : '123456';
    for (let i = 0; i < 5; i++) {
      await call(app, 'POST', '/v1/auth/verify-email', { email, code: wrong });
    }
    const res = await call(app, 'POST', '/v1/auth/verify-email', { email, code: right });
    assert.equal(res.statusCode, 400);
  });

  test('without SMTP, sign-up signs in at once and reset is unavailable', async () => {
    let res = await call(noMailApp, 'POST', '/v1/auth/signup', { email: 'dayo@example.com', password: 'dayo-pass1', display_name: 'Dayo' });
    assert.equal(res.statusCode, 201);
    assert.equal(res.json().status, 'signed_in');
    assert.ok(res.json().session.access_token);
    res = await call(noMailApp, 'POST', '/v1/auth/password/forgot', { email: 'dayo@example.com' });
    assert.equal(res.statusCode, 503);
  });

  test('requests without a valid token are refused', async () => {
    let res = await call(app, 'GET', '/v1/me/data');
    assert.equal(res.statusCode, 401);
    res = await call(app, 'GET', '/v1/me/data', undefined, 'not-a-token');
    assert.equal(res.statusCode, 401);
    res = await call(app, 'POST', '/v1/auth/login', { email: 'nobody@example.com', password: 'whatever1' });
    assert.equal(res.statusCode, 401);
  });
});
