import { createClient } from 'npm:@supabase/supabase-js@2';

type WeatherSnapshot = {
  weather_code: number;
  temperature_2m: number;
  precipitation: number;
  wind_speed_10m: number;
};

type WeatherRow = {
  user_id: string;
  current_latitude: number | null;
  current_longitude: number | null;
  location_updated_at: string | null;
  last_weather_snapshot: WeatherSnapshot | null;
};

Deno.serve(async (request) => {
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const expected = Deno.env.get('CRON_SECRET') ?? '';
  if (!expected || !constantTimeEquals(request.headers.get('x-cron-secret') ?? '', expected)) {
    return json({ error: 'Unauthorized' }, 401);
  }

  const service = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  );
  const { data: subscriptions, error } = await service
    .from('user_data')
    .select('user_id, current_latitude, current_longitude, location_updated_at, last_weather_snapshot')
    .eq('weather_alerts_enabled', true)
    .not('current_latitude', 'is', null)
    .not('current_longitude', 'is', null);
  if (error) return json({ error: 'Could not load weather subscriptions' }, 500);

  const freshAfter = Date.now() - 2 * 60 * 60 * 1000;
  let checked = 0;
  let delivered = 0;
  for (const row of (subscriptions ?? []) as WeatherRow[]) {
    if (!row.location_updated_at || Date.parse(row.location_updated_at) < freshAfter) continue;
    const weatherUrl = new URL('https://api.open-meteo.com/v1/forecast');
    weatherUrl.search = new URLSearchParams({
      latitude: String(row.current_latitude),
      longitude: String(row.current_longitude),
      current: 'temperature_2m,precipitation,weather_code,wind_speed_10m',
      temperature_unit: 'celsius',
      wind_speed_unit: 'kmh',
      timezone: 'auto',
    }).toString();

    try {
      const response = await fetch(weatherUrl, { headers: { 'User-Agent': 'TimeMe/1.0 weather-alerts' } });
      if (!response.ok) continue;
      const payload = await response.json();
      const snapshot = payload.current as WeatherSnapshot;
      checked++;

      if (row.last_weather_snapshot && weatherChanged(row.last_weather_snapshot, snapshot)) {
        const { data: devices } = await service
          .from('push_devices')
          .select('token')
          .eq('user_id', row.user_id);
        const body = `${description(snapshot.weather_code)}, ${Math.round(snapshot.temperature_2m)}°C, ${Math.round(snapshot.wind_speed_10m)} km/h wind near your last location.`;
        for (const device of devices ?? []) {
          if (await sendFcm(device.token, 'Weather changed near you', body)) delivered++;
        }
      }

      await service.from('user_data').update({
        last_weather_snapshot: { ...snapshot, sampled_at: new Date().toISOString() },
      }).eq('user_id', row.user_id);
    } catch (_) {
      // One user's provider or push failure must not stop the other subscriptions.
    }
  }
  return json({ checked, delivered });
});

function weatherChanged(previous: WeatherSnapshot, next: WeatherSnapshot) {
  return previous.weather_code !== next.weather_code ||
    (previous.precipitation === 0 && next.precipitation > 0) ||
    (previous.precipitation > 0 && next.precipitation === 0) ||
    Math.abs(previous.temperature_2m - next.temperature_2m) >= 5 ||
    Math.abs(previous.wind_speed_10m - next.wind_speed_10m) >= 20;
}

async function sendFcm(token: string, title: string, body: string): Promise<boolean> {
  const projectId = Deno.env.get('FCM_PROJECT_ID');
  const clientEmail = Deno.env.get('FCM_CLIENT_EMAIL');
  const privateKey = Deno.env.get('FCM_PRIVATE_KEY');
  if (!projectId || !clientEmail || !privateKey) return false;

  const accessToken = await fcmAccessToken(clientEmail, privateKey);
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        notification: { title, body },
        android: { priority: 'high' },
        apns: { payload: { aps: { sound: 'default' } } },
        webpush: { notification: { title, body, icon: '/icons/Icon-192.png' } },
      },
    }),
  });
  return response.ok;
}

async function fcmAccessToken(clientEmail: string, pem: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${base64Url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${base64Url(JSON.stringify({
    iss: clientEmail,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }))}`;
  const normalizedPem = pem.replace(/\\n/g, '\n');
  const pkcs8 = normalizedPem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, '');
  const key = await crypto.subtle.importKey(
    'pkcs8',
    Uint8Array.from(atob(pkcs8), (char) => char.charCodeAt(0)),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
  const assertion = `${unsigned}.${base64UrlBytes(new Uint8Array(signature))}`;
  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!response.ok) throw new Error('Firebase authentication failed');
  return (await response.json()).access_token as string;
}

function base64Url(value: string) {
  return base64UrlBytes(new TextEncoder().encode(value));
}

function base64UrlBytes(value: Uint8Array) {
  let binary = '';
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

function constantTimeEquals(a: string, b: string) {
  const left = new TextEncoder().encode(a);
  const right = new TextEncoder().encode(b);
  if (left.length !== right.length) return false;
  let result = 0;
  for (let index = 0; index < left.length; index++) result |= left[index] ^ right[index];
  return result === 0;
}

function description(code: number) {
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

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}
