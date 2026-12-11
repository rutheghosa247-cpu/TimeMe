import type { FastifyInstance } from 'fastify';
import { transaction } from '../db.ts';
import { badRequest, body, bool, isObject, num, requireUser, str, type Deps } from '../http.ts';

export const maxTripsPerSync = 20_000;

/** A trip as stored: the app's JSON plus columns copied out for queries. */
export type TripRow = {
  id: string;
  data: Record<string, unknown>;
  mode: string;
  start_at: string;
  end_at: string;
  duration_ms: number;
  auto_tracked: boolean;
  start_latitude: number | null;
  start_longitude: number | null;
  end_latitude: number | null;
  end_longitude: number | null;
};

const isInt = (value: unknown): value is number => typeof value === 'number' && Number.isSafeInteger(value);

function point(value: unknown): { latitude: number; longitude: number } | null {
  if (!isObject(value)) return null;
  const { latitude, longitude } = value;
  if (typeof latitude !== 'number' || typeof longitude !== 'number') return null;
  if (Math.abs(latitude) > 90 || Math.abs(longitude) > 180) return null;
  return { latitude, longitude };
}

/**
 * Validates one trip from the app (see Trip.toJson in lib/models/trip.dart).
 * Throws a 400 naming the trip's position when it is unusable.
 */
export function tripRow(value: unknown, index: number): TripRow {
  const fail = (why: string) => badRequest(`Trip ${index + 1} ${why}.`);
  if (!isObject(value)) throw fail('is not an object');
  const { id, startAt, endAt, durationMs, mode, autoTracked } = value;
  if (typeof id !== 'string' || id.length === 0 || id.length > 100) throw fail('has no valid id');
  if (!isInt(startAt) || !isInt(endAt) || startAt <= 0 || endAt < startAt) throw fail('has invalid times');
  if (!isInt(durationMs) || durationMs < 0) throw fail('has an invalid duration');
  if (typeof mode !== 'string' || mode.length === 0 || mode.length > 40) throw fail('has no valid mode');
  const start = point(value.startLocation);
  const end = point(value.endLocation);
  return {
    id,
    data: value,
    mode,
    start_at: new Date(startAt).toISOString(),
    end_at: new Date(endAt).toISOString(),
    duration_ms: durationMs,
    auto_tracked: autoTracked === true,
    start_latitude: start?.latitude ?? null,
    start_longitude: start?.longitude ?? null,
    end_latitude: end?.latitude ?? null,
    end_longitude: end?.longitude ?? null,
  };
}

export function meRoutes(app: FastifyInstance, deps: Deps) {
  const { db } = deps;

  app.get('/v1/me/profile', async (request) => {
    const userId = await requireUser(request, deps);
    const profile = (
      await db.query('select display_name, goal_minutes from profiles where user_id = $1', [userId])
    ).rows[0];
    return { profile: profile ?? null };
  });

  app.put('/v1/me/profile', async (request) => {
    const userId = await requireUser(request, deps);
    const input = body(request);
    const displayName = str(input, 'display_name', 80).trim();
    const goal = Math.round(num(input, 'goal_minutes', 1, 1440));
    const profile = (
      await db.query(
        `insert into profiles (user_id, display_name, goal_minutes) values ($1, $2, $3)
         on conflict (user_id) do update
           set display_name = excluded.display_name, goal_minutes = excluded.goal_minutes, updated_at = now()
         returning display_name, goal_minutes`,
        [userId, displayName, goal],
      )
    ).rows[0];
    return { profile };
  });

  // The app's full cloud copy: trips, settings, active trip, selected mode.
  app.get('/v1/me/data', async (request) => {
    const userId = await requireUser(request, deps);
    const [state, trips] = await Promise.all([
      db.query('select active_trip, settings, selected_mode from user_data where user_id = $1', [userId]),
      db.query<{ data: unknown }>('select data from trips where user_id = $1 order by start_at desc', [userId]),
    ]);
    const row = state.rows[0];
    if (!row && trips.rows.length === 0) return { data: null };
    return {
      data: {
        trips: trips.rows.map((trip) => trip.data),
        active_trip: row?.active_trip ?? null,
        settings: row?.settings ?? {},
        selected_mode: row?.selected_mode ?? 'walking',
      },
    };
  });

  // Replaces the cloud copy with the app's. Trips missing from the upload are
  // deleted, matching what the app holds; unchanged trips are not rewritten.
  app.put('/v1/me/data', async (request) => {
    const userId = await requireUser(request, deps);
    const input = body(request);
    if (!Array.isArray(input.trips)) throw badRequest('"trips" must be a list.');
    if (input.trips.length > maxTripsPerSync) throw badRequest(`At most ${maxTripsPerSync} trips can be synced.`);
    const settings = input.settings ?? {};
    if (!isObject(settings)) throw badRequest('"settings" must be an object.');
    const activeTrip = input.active_trip ?? null;
    if (activeTrip !== null && !isObject(activeTrip)) throw badRequest('"active_trip" must be an object or null.');
    const selectedMode = str(input, 'selected_mode', 40);

    const byId = new Map<string, TripRow>();
    input.trips.forEach((trip: unknown, index: number) => {
      const row = tripRow(trip, index);
      if (!byId.has(row.id)) byId.set(row.id, row);
    });
    const rows = [...byId.values()];
    const weatherOn = settings.weatherAlerts === true;

    await transaction(db, async (client) => {
      await client.query(
        `insert into user_data (user_id, active_trip, settings, selected_mode, weather_alerts_enabled)
         values ($1, $2, $3, $4, $5)
         on conflict (user_id) do update set
           active_trip = excluded.active_trip,
           settings = excluded.settings,
           selected_mode = excluded.selected_mode,
           weather_alerts_enabled = excluded.weather_alerts_enabled,
           -- Turning weather alerts off clears the stored location.
           current_latitude = case when excluded.weather_alerts_enabled then user_data.current_latitude end,
           current_longitude = case when excluded.weather_alerts_enabled then user_data.current_longitude end,
           location_updated_at = case when excluded.weather_alerts_enabled then user_data.location_updated_at end,
           last_weather_snapshot = case when excluded.weather_alerts_enabled then user_data.last_weather_snapshot end,
           updated_at = now()`,
        [userId, activeTrip === null ? null : JSON.stringify(activeTrip), JSON.stringify(settings), selectedMode, weatherOn],
      );
      if (rows.length > 0) {
        await client.query(
          `insert into trips (user_id, id, data, mode, start_at, end_at, duration_ms, auto_tracked,
                              start_latitude, start_longitude, end_latitude, end_longitude)
           select $1, r.id, r.data, r.mode, r.start_at, r.end_at, r.duration_ms, r.auto_tracked,
                  r.start_latitude, r.start_longitude, r.end_latitude, r.end_longitude
             from jsonb_to_recordset($2::jsonb) as r(
               id text, data jsonb, mode text, start_at timestamptz, end_at timestamptz,
               duration_ms bigint, auto_tracked boolean, start_latitude double precision,
               start_longitude double precision, end_latitude double precision, end_longitude double precision)
           on conflict (user_id, id) do update set
             data = excluded.data, mode = excluded.mode, start_at = excluded.start_at,
             end_at = excluded.end_at, duration_ms = excluded.duration_ms,
             auto_tracked = excluded.auto_tracked, start_latitude = excluded.start_latitude,
             start_longitude = excluded.start_longitude, end_latitude = excluded.end_latitude,
             end_longitude = excluded.end_longitude, updated_at = now()
           where trips.data is distinct from excluded.data`,
          [userId, JSON.stringify(rows)],
        );
      }
      await client.query('delete from trips where user_id = $1 and not (id = any($2::text[]))', [
        userId,
        rows.map((row) => row.id),
      ]);
    });
    return { trips: rows.length };
  });

  // Latest device location for server-side weather alerts. Sending
  // enabled=false clears it.
  app.put('/v1/me/weather-location', async (request) => {
    const userId = await requireUser(request, deps);
    const input = body(request);
    const enabled = bool(input, 'enabled');
    const latitude = enabled ? num(input, 'latitude', -90, 90) : null;
    const longitude = enabled ? num(input, 'longitude', -180, 180) : null;
    await db.query(
      `insert into user_data (user_id, weather_alerts_enabled, current_latitude, current_longitude, location_updated_at)
       values ($1, $2, $3, $4, case when $2 then now() end)
       on conflict (user_id) do update set
         weather_alerts_enabled = excluded.weather_alerts_enabled,
         current_latitude = excluded.current_latitude,
         current_longitude = excluded.current_longitude,
         location_updated_at = excluded.location_updated_at,
         last_weather_snapshot = case when excluded.weather_alerts_enabled then user_data.last_weather_snapshot end,
         updated_at = now()`,
      [userId, enabled, latitude, longitude],
    );
    return { enabled };
  });

  app.put('/v1/me/push-devices', async (request) => {
    const userId = await requireUser(request, deps);
    const input = body(request);
    const token = str(input, 'token', 4096).trim();
    const platform = str(input, 'platform', 10);
    if (!token) throw badRequest('"token" is required.');
    if (!['android', 'ios', 'web'].includes(platform)) throw badRequest('"platform" must be android, ios or web.');
    // A token belongs to one device; if another account registered it on this
    // device earlier, it moves to the account signed in now.
    await db.query(
      `insert into push_devices (token, user_id, platform) values ($1, $2, $3)
       on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now()`,
      [token, userId, platform],
    );
    return { registered: true };
  });

  app.delete('/v1/me/push-devices', async (request, reply) => {
    const userId = await requireUser(request, deps);
    await db.query('delete from push_devices where user_id = $1', [userId]);
    return reply.status(204).send();
  });

  // Everything stored about the account, for the user to download.
  app.get('/v1/me/export', async (request, reply) => {
    const userId = await requireUser(request, deps);
    const [account, profile, data, trips, devices] = await Promise.all([
      db.query('select id, email, email_verified_at, created_at from users where id = $1', [userId]),
      db.query('select display_name, goal_minutes, created_at, updated_at from profiles where user_id = $1', [userId]),
      db.query(
        `select active_trip, settings, selected_mode, weather_alerts_enabled, current_latitude,
                current_longitude, location_updated_at, last_weather_snapshot, updated_at
           from user_data where user_id = $1`,
        [userId],
      ),
      db.query('select data from trips where user_id = $1 order by start_at desc', [userId]),
      db.query('select token, platform, updated_at from push_devices where user_id = $1', [userId]),
    ]);
    reply.header('Content-Disposition', 'attachment; filename="timeme-account-export.json"');
    return {
      exported_at: new Date().toISOString(),
      account: account.rows[0] ?? null,
      profile: profile.rows[0] ?? null,
      data: data.rows[0] ?? null,
      trips: trips.rows.map((row) => row.data),
      push_devices: devices.rows,
    };
  });

  // Deletes the account and, through foreign keys, every row that belongs to it.
  app.delete('/v1/me', async (request) => {
    const userId = await requireUser(request, deps);
    await db.query('delete from users where id = $1', [userId]);
    return { deleted: true };
  });
}
