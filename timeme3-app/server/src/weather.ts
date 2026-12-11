import type { FastifyBaseLogger } from 'fastify';
import type { Db } from './db.ts';
import type { Push } from './fcm.ts';

export type WeatherSnapshot = {
  weather_code: number;
  temperature_2m: number;
  precipitation: number;
  wind_speed_10m: number;
};

type Subscription = {
  user_id: string;
  current_latitude: number;
  current_longitude: number;
  last_weather_snapshot: WeatherSnapshot | null;
};

const intervalMs = 15 * 60 * 1000;
/** Locations older than this are ignored: the user has probably moved. */
const freshForHours = 2;

export function weatherChanged(previous: WeatherSnapshot, next: WeatherSnapshot): boolean {
  return (
    previous.weather_code !== next.weather_code ||
    (previous.precipitation === 0 && next.precipitation > 0) ||
    (previous.precipitation > 0 && next.precipitation === 0) ||
    Math.abs(previous.temperature_2m - next.temperature_2m) >= 5 ||
    Math.abs(previous.wind_speed_10m - next.wind_speed_10m) >= 20
  );
}

export function describeWeather(code: number): string {
  if (code === 0) return 'Clear skies';
  if ([1, 2, 3].includes(code)) return 'Cloudy';
  if ([45, 48].includes(code)) return 'Fog';
  if (code >= 51 && code <= 67) return 'Rain';
  if (code >= 71 && code <= 77) return 'Snow';
  if (code >= 80 && code <= 82) return 'Rain showers';
  if (code >= 85 && code <= 86) return 'Snow showers';
  if (code >= 95) return 'Thunderstorms';
  return 'Changing weather';
}

async function currentWeather(latitude: number, longitude: number): Promise<WeatherSnapshot | null> {
  const url = new URL('https://api.open-meteo.com/v1/forecast');
  url.search = new URLSearchParams({
    latitude: String(latitude),
    longitude: String(longitude),
    current: 'temperature_2m,precipitation,weather_code,wind_speed_10m',
    temperature_unit: 'celsius',
    wind_speed_unit: 'kmh',
    timezone: 'auto',
  }).toString();
  const response = await fetch(url, {
    headers: { 'User-Agent': 'TimeMe/1.0 weather-alerts' },
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) return null;
  const payload = (await response.json()) as { current?: WeatherSnapshot };
  return payload.current ?? null;
}

/** One pass over every user with weather alerts on and a recent location. */
export async function runWeatherAlerts(db: Db, push: Push, log: FastifyBaseLogger) {
  const { rows } = await db.query<Subscription>(
    `select user_id, current_latitude, current_longitude, last_weather_snapshot
       from user_data
      where weather_alerts_enabled
        and current_latitude is not null and current_longitude is not null
        and location_updated_at > now() - make_interval(hours => $1)`,
    [freshForHours],
  );
  let checked = 0;
  let delivered = 0;
  for (const row of rows) {
    // One user's provider or push failure must not stop the others.
    try {
      const snapshot = await currentWeather(row.current_latitude, row.current_longitude);
      if (!snapshot) continue;
      checked++;
      if (row.last_weather_snapshot && weatherChanged(row.last_weather_snapshot, snapshot)) {
        const devices = await db.query<{ token: string }>('select token from push_devices where user_id = $1', [
          row.user_id,
        ]);
        const body =
          `${describeWeather(snapshot.weather_code)}, ${Math.round(snapshot.temperature_2m)}°C, ` +
          `${Math.round(snapshot.wind_speed_10m)} km/h wind near your last location.`;
        for (const { token } of devices.rows) {
          const result = await push.send(token, 'Weather changed near you', body);
          if (result === 'sent') delivered++;
          if (result === 'invalid_token') await db.query('delete from push_devices where token = $1', [token]);
        }
      }
      await db.query(
        `update user_data set last_weather_snapshot = $2 where user_id = $1 and weather_alerts_enabled`,
        [row.user_id, JSON.stringify({ ...snapshot, sampled_at: new Date().toISOString() })],
      );
    } catch (error) {
      log.warn({ err: error, user: row.user_id }, 'weather alert check failed');
    }
  }
  log.info({ subscriptions: rows.length, checked, delivered }, 'weather alerts run');
}

/** Runs the check every 15 minutes; never two runs at once. Returns a stop function. */
export function scheduleWeatherAlerts(db: Db, push: Push, log: FastifyBaseLogger): () => void {
  let running = false;
  const tick = async () => {
    if (running) return;
    running = true;
    try {
      await runWeatherAlerts(db, push, log);
    } catch (error) {
      log.error({ err: error }, 'weather alerts run failed');
    } finally {
      running = false;
    }
  };
  const timer = setInterval(tick, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}
