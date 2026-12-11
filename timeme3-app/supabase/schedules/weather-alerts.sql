-- First save the project URL and a long random secret in Supabase Vault:
-- select vault.create_secret('https://<project-ref>.supabase.co', 'timeme_project_url');
-- select vault.create_secret('<long-random-cron-secret>', 'timeme_weather_cron_secret');
-- Set the matching CRON_SECRET with: supabase secrets set CRON_SECRET=<same-secret>

create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.schedule(
  'timeme-weather-alerts-every-15-minutes',
  '*/15 * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'timeme_project_url') || '/functions/v1/weather-alerts',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'timeme_weather_cron_secret')
    ),
    body := jsonb_build_object('scheduled_at', now()),
    timeout_milliseconds := 10000
  );
  $$
);
