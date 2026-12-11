create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '',
  goal_minutes integer not null default 30 check (goal_minutes between 1 and 1440),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_data (
  user_id uuid primary key references auth.users (id) on delete cascade,
  trips jsonb not null default '[]'::jsonb check (jsonb_typeof(trips) = 'array'),
  active_trip jsonb,
  settings jsonb not null default '{}'::jsonb check (jsonb_typeof(settings) = 'object'),
  selected_mode text not null default 'walking',
  weather_alerts_enabled boolean not null default false,
  current_latitude double precision,
  current_longitude double precision,
  location_updated_at timestamptz,
  last_weather_snapshot jsonb,
  updated_at timestamptz not null default now(),
  check ((current_latitude is null) = (current_longitude is null)),
  check (current_latitude is null or current_latitude between -90 and 90),
  check (current_longitude is null or current_longitude between -180 and 180)
);

create table if not exists public.push_devices (
  token text primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  platform text not null check (platform in ('android', 'ios', 'web')),
  updated_at timestamptz not null default now()
);

create index if not exists push_devices_user_id_idx on public.push_devices (user_id);
create index if not exists user_data_weather_enabled_idx
  on public.user_data (weather_alerts_enabled, location_updated_at)
  where weather_alerts_enabled;

alter table public.profiles enable row level security;
alter table public.user_data enable row level security;
alter table public.push_devices enable row level security;

revoke all on public.profiles, public.user_data, public.push_devices from anon;
grant select, insert, update, delete on public.profiles, public.user_data, public.push_devices to authenticated;

drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
drop policy if exists "profiles_delete_own" on public.profiles;
create policy "profiles_delete_own" on public.profiles
  for delete to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "user_data_select_own" on public.user_data;
create policy "user_data_select_own" on public.user_data
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "user_data_insert_own" on public.user_data;
create policy "user_data_insert_own" on public.user_data
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "user_data_update_own" on public.user_data;
create policy "user_data_update_own" on public.user_data
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
drop policy if exists "user_data_delete_own" on public.user_data;
create policy "user_data_delete_own" on public.user_data
  for delete to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "push_devices_select_own" on public.push_devices;
create policy "push_devices_select_own" on public.push_devices
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "push_devices_insert_own" on public.push_devices;
create policy "push_devices_insert_own" on public.push_devices
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "push_devices_update_own" on public.push_devices;
create policy "push_devices_update_own" on public.push_devices
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
drop policy if exists "push_devices_delete_own" on public.push_devices;
create policy "push_devices_delete_own" on public.push_devices
  for delete to authenticated using ((select auth.uid()) = user_id);

create or replace function public.create_time_me_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (user_id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''))
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_time_me on auth.users;
create trigger on_auth_user_created_time_me
  after insert on auth.users
  for each row execute procedure public.create_time_me_profile();

revoke all on function public.create_time_me_profile() from public, anon, authenticated;

