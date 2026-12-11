# TimeMe APIs and backend

**Prepared:** 29 November 2026  
**Scope:** `timeme3-app` only

## Current deployment status

The Flutter client and Supabase backend code are implemented in this project, but no Supabase or Firebase project is connected in this workspace. Real signup, cloud sync, account export/deletion, and closed-app push alerts become live after project configuration and deployment. Until then, the app remains usable locally; accounts are unavailable and notifications are on-device only.

## System relationship

```mermaid
flowchart LR
  App[TimeMe Flutter app]
  Local[(SharedPreferences local cache)]
  Auth[Supabase Auth]
  DB[(Supabase Postgres)]
  Export[Export Edge Function]
  Delete[Delete Edge Function]
  Cron[Supabase Cron every 15 min]
  Weather[Open-Meteo]
  Push[Weather alert Edge Function]
  FCM[Firebase Cloud Messaging]
  Device[Android, iOS, or Web device]
  OSM[OpenStreetMap tiles and Nominatim]
  Route[OpenStreetMap routing service]

  App <--> Local
  App <-->|signup, sign-in, password reset, session| Auth
  App <-->|RLS-protected profile and account snapshot| DB
  App -->|authorized JSON export| Export
  App -->|authorized account deletion| Delete
  Export --> DB
  Delete --> Auth
  DB -->|15 minute schedule| Cron
  Cron -->|shared-secret request| Push
  Push -->|weather query by latest opted-in location| Weather
  Push -->|notification request| FCM
  FCM --> Device
  Device -->|push token and opted-in latest location| DB
  App -->|map tiles and place text| OSM
  App -->|route coordinates| Route
  App -->|foreground weather query| Weather
```

Supabase is the app's account/data backend. Firebase is used only as the push delivery channel. OpenStreetMap, its geocoder/routing service, and Open-Meteo are independent third-party APIs called directly by the app or scheduled weather function.

## API inventory

### Supabase Auth

**Caller:** Flutter `supabase_flutter`. **Endpoints:** signup `POST /auth/v1/signup`; email/password sign-in `POST /auth/v1/token?grant_type=password`; session refresh `POST /auth/v1/token?grant_type=refresh_token`; sign-out `POST /auth/v1/logout`; password reset `POST /auth/v1/recover`; password update `PUT /auth/v1/user`. **Data:** email and password over TLS, plus display name at signup. **Relationship:** Auth creates the identity used by database policies. The SDK restores sessions and refreshes tokens. With email confirmation enabled, signup returns no session until the user confirms their address.

### Supabase PostgREST

**Caller:** Flutter client. **Endpoints:** `/rest/v1/profiles`, `/rest/v1/user_data`, and `/rest/v1/push_devices` for select/upsert/delete operations. **Data:** profile, trips, active trip, settings, transport choice, push token, and optional current location. **Relationship:** Each request is authenticated; row-level security restricts every row to `auth.uid() = user_id`.

### `export-my-data` Edge Function

**Caller:** Flutter client, `POST /functions/v1/export-my-data` with the user's bearer token. **Data:** Supabase access token. **Relationship:** Verifies the caller, reads only their account/profile/snapshot/device records using server credentials, and returns JSON for sharing.

### `delete-my-account` Edge Function

**Caller:** Flutter client, `POST /functions/v1/delete-my-account` with the user's bearer token. **Data:** Supabase access token. **Relationship:** Verifies the caller and deletes that Auth user. Foreign-key cascades remove profile, synced data, and registered push tokens; the app then removes local account records.

### `weather-alerts` Edge Function

**Caller:** Supabase Cron invokes `POST /functions/v1/weather-alerts` every 15 minutes with an `x-cron-secret`. **Data:** A shared secret; the function then reads opted-in subscriptions and latest locations. **Relationship:** Skips locations older than two hours, queries weather, compares the previous snapshot, and pushes only on a detected change. JWT verification is disabled for this function, which checks its own high-entropy secret.

### Open-Meteo Forecast API

**Caller:** Flutter while in the foreground and the scheduled Edge Function while the app may be closed. **Endpoint:** `GET https://api.open-meteo.com/v1/forecast`. **Data:** Latitude/longitude and fields for current temperature, precipitation, weather code, and wind. **Relationship:** Provides current weather for display and scheduled change checks. No TimeMe server proxy is used.

### OpenStreetMap tile server

**Caller:** `flutter_map` directly requests `https://tile.openstreetmap.org/{z}/{x}/{y}.png`. **Data:** Tile coordinates derived from the map view. **Relationship:** Draws the street map and requires OpenStreetMap attribution.

### Nominatim geocoder

**Caller:** Flutter client, `GET https://nominatim.openstreetmap.org/search`. **Data:** User-entered place text. **Relationship:** Returns place names and coordinates for map search; the search text is sent to this external service.

### `routing.openstreetmap.de`

**Caller:** Flutter client, `GET /routed-{foot,bike,car}/route/v1/driving/{coordinates}`. **Data:** Origin and destination coordinates and route preferences. **Relationship:** Returns route geometry, duration, distance, and steps. Walking, cycling, car/Okada, and bus map to the service's foot/bike/car profiles.

### Firebase Cloud Messaging HTTP v1

**Caller:** Weather Edge Function, `POST https://fcm.googleapis.com/v1/projects/{project}/messages:send`. **Data:** FCM device token and weather notification title/body. **Relationship:** Delivers remote notifications via Android, Apple Push Notification service (through Firebase), or Web Push. Service-account credentials stay in Edge Function secrets.

### Device location, motion, and local notifications

**Caller:** Flutter plugins use Android/iOS/Web platform services. **Data:** Location and motion signals remain on the device except for the weather-alert location described below. **Relationship:** Supports trip tracking and local notifications. These are platform APIs, not TimeMe backend endpoints.

## Data storage and sync

### Local cache

`SharedPreferences` keeps trips, active trip, settings, profile, and transport selection on the device. Local writes happen first. If the cloud is unavailable, the local copy remains usable and TimeMe reports a sync problem.

### Supabase tables

- `profiles`: auth user ID, display name, daily goal, and timestamps.
- `user_data`: trip history, active trip, settings, selected transport mode, and weather-alert state/location/snapshot.
- `push_devices`: FCM token and platform for each signed-in device.

After a new account is created, existing local trips are uploaded. When signing into an account with cloud data, TimeMe merges locally held trip IDs with cloud trips (cloud version wins on duplicate IDs); account settings and profile come from the cloud. Subsequent trip, active-trip, settings, and mode changes update the local cache and cloud snapshot.

RLS is enabled on every public table. Anonymous users have no table privileges. Signed-in users can access only rows whose `user_id` matches their verified Supabase Auth ID. Edge Functions use service credentials only after verifying the request's access token, then explicitly filter by that verified user ID.

## Weather location and notification privacy

Remote weather alerts require a signed-in user to enable **Weather change alerts**, grant notification permission, and register an FCM token. While enabled, the app sends one latest device location to `user_data` at most once every 15 minutes. It does not upload the continuous GPS trail. The scheduled function ignores a location older than two hours. Turning alerts off clears the stored coordinates and removes the account's push-device token registrations. Account deletion cascades the remaining records.

With no Firebase setup, the app can still show weather and issue local notifications while running. Closed-app alerts need the scheduled function, Firebase project/service-account secrets, and platform push configuration (APNs for iOS and VAPID/service worker for Web).

## Backend files

- `lib/backend.dart`: Supabase client, auth, profile/snapshot persistence, export/delete calls, and Firebase runtime configuration.
- `supabase/migrations/202611290001_initial_backend.sql`: tables, constraints, foreign keys, grants, RLS policies, and profile-creation trigger.
- `supabase/functions/export-my-data`: authenticated server-side export.
- `supabase/functions/delete-my-account`: authenticated account deletion.
- `supabase/functions/weather-alerts`: scheduled Open-Meteo checks and FCM delivery.
- `supabase/schedules/weather-alerts.sql`: 15-minute Cron job using secret values in Vault.
- `backend.json.example`: public client configuration template. Copy to ignored `backend.json`; do not put Supabase service-role or Firebase service-account secrets here.

## Setup needed to activate it

1. Create a Supabase project, enable email/password Auth and email confirmation, and allow redirects `timeme://login-callback/` plus the local/production web origins.
2. Link the Supabase CLI to the project, run `supabase db push`, and deploy the three Edge Functions. Set the weather function's `CRON_SECRET`, Firebase project ID, service-account email, and private key as Edge Function secrets.
3. Create Android/iOS/Web apps in Firebase. Put only the public Firebase app options and Supabase URL/publishable key in the local `backend.json`. Replace the public Firebase config placeholders in `web/firebase-messaging-sw.js`; add the web VAPID key.
4. Upload an APNs authentication key in Firebase for iOS. For Web, serve the app over HTTPS outside localhost and register the Firebase messaging service worker.
5. Store the Supabase URL and matching cron secret in Supabase Vault, then run `supabase/schedules/weather-alerts.sql` in the SQL editor.
6. Run `flutter pub get` and start Flutter with `--dart-define-from-file=backend.json`.

Do not ship `backend.json`, the Firebase service-account private key, or the Supabase service-role key. The Supabase publishable key and Firebase client options are public app configuration; RLS and Edge Function authorization are the security boundary.

## APIs deliberately left direct

The map tile, search, routing, and foreground weather calls remain direct to their existing providers. TimeMe does not currently proxy them, cache them, enforce per-user quotas, or monitor provider usage. Those controls can be added later if traffic volume, provider terms, or reliability requirements call for them. Do not send third-party service credentials from the app if a provider later introduces private API keys; put those calls behind a server function instead.

## References

- [Supabase Flutter quickstart](https://supabase.com/docs/guides/getting-started/quickstarts/flutter)
- [Supabase Flutter user management tutorial](https://supabase.com/docs/guides/getting-started/tutorials/with-flutter)
- [Supabase Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Supabase scheduled Edge Functions](https://supabase.com/docs/guides/functions/schedule-functions)
- [Supabase push notification example](https://supabase.com/docs/guides/functions/examples/push-notifications?platform=fcm)
- [Firebase Messaging for Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/client)
