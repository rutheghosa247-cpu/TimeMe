import assert from 'node:assert/strict';
import { test } from 'node:test';
import { hashPassword, verifyPassword } from '../src/auth/passwords.ts';
import { tripRow } from '../src/routes/me.ts';
import { weatherChanged, type WeatherSnapshot } from '../src/weather.ts';

test('passwords verify only with the right password', async () => {
  const hash = await hashPassword('correct horse');
  assert.match(hash, /^scrypt\$/);
  assert.equal(await verifyPassword('correct horse', hash), true);
  assert.equal(await verifyPassword('wrong horse', hash), false);
  assert.equal(await verifyPassword('correct horse', 'not-a-hash'), false);
});

const trip = {
  id: 't1',
  startAt: 1_765_440_000_000,
  endAt: 1_765_441_800_000,
  durationMs: 1_800_000,
  mode: 'okada',
  autoTracked: true,
  startLocation: { latitude: 6.5244, longitude: 3.3792 },
  endLocation: null,
};

test('tripRow copies query columns out of the app JSON', () => {
  const row = tripRow(trip, 0);
  assert.equal(row.id, 't1');
  assert.equal(row.mode, 'okada');
  assert.equal(row.start_at, '2025-12-11T08:00:00.000Z');
  assert.equal(row.duration_ms, 1_800_000);
  assert.equal(row.auto_tracked, true);
  assert.equal(row.start_latitude, 6.5244);
  assert.equal(row.end_latitude, null);
  assert.deepEqual(row.data, trip);
});

test('tripRow rejects unusable trips and names their position', () => {
  assert.throws(() => tripRow({ ...trip, id: '' }, 2), /Trip 3 has no valid id/);
  assert.throws(() => tripRow({ ...trip, endAt: trip.startAt - 1 }, 0), /invalid times/);
  assert.throws(() => tripRow({ ...trip, durationMs: -1 }, 0), /invalid duration/);
  assert.throws(() => tripRow('nope', 0), /not an object/);
});

test('tripRow ignores malformed locations instead of failing', () => {
  const row = tripRow({ ...trip, startLocation: { latitude: 'x', longitude: 3 } }, 0);
  assert.equal(row.start_latitude, null);
});

test('weatherChanged flags meaningful changes only', () => {
  const base: WeatherSnapshot = { weather_code: 1, temperature_2m: 30, precipitation: 0, wind_speed_10m: 10 };
  assert.equal(weatherChanged(base, { ...base, temperature_2m: 32 }), false);
  assert.equal(weatherChanged(base, { ...base, temperature_2m: 25 }), true);
  assert.equal(weatherChanged(base, { ...base, precipitation: 0.4 }), true);
  assert.equal(weatherChanged(base, { ...base, weather_code: 61 }), true);
  assert.equal(weatherChanged(base, { ...base, wind_speed_10m: 31 }), true);
});
