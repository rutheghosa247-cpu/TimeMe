import { createClient } from 'npm:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  const authorization = request.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return json({ error: 'Sign in required' }, 401);

  const url = Deno.env.get('SUPABASE_URL')!;
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')!;
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const authClient = createClient(url, anonKey, { global: { headers: { Authorization: authorization } } });
  const accessToken = authorization.slice('Bearer '.length);
  const { data: { user }, error: authError } = await authClient.auth.getUser(accessToken);
  if (authError || !user) return json({ error: 'Invalid session' }, 401);

  const admin = createClient(url, serviceKey);
  const [profile, data, devices] = await Promise.all([
    admin.from('profiles').select('display_name, goal_minutes, created_at, updated_at').eq('user_id', user.id).maybeSingle(),
    admin.from('user_data').select('trips, active_trip, settings, selected_mode, weather_alerts_enabled, current_latitude, current_longitude, location_updated_at, last_weather_snapshot, updated_at').eq('user_id', user.id).maybeSingle(),
    admin.from('push_devices').select('token, platform, updated_at').eq('user_id', user.id),
  ]);
  if (profile.error || data.error || devices.error) return json({ error: 'Could not export account data' }, 500);

  return json({
    exported_at: new Date().toISOString(),
    account: { id: user.id, email: user.email, created_at: user.created_at },
    profile: profile.data,
    data: data.data,
    push_devices: devices.data,
  }, 200, { 'Content-Disposition': 'attachment; filename="timeme-account-export.json"' });
});

function json(body: unknown, status = 200, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json', ...headers },
  });
}
