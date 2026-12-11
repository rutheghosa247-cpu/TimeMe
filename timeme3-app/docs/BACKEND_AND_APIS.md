# TimeMe APIs and backend

**Updated:** 11 December 2026  
**Scope:** `timeme3-app` only

## Current deployment status

TimeMe's backend is its own API, `timeme-api`, in [`server/`](../server/). It runs on the itecony VPS behind nginx at `https://api-v1-timeme.itecony.net` and stores data in the VPS's Postgres. It replaced the earlier Supabase design, which was never deployed, so no data was migrated.

Without `TIMEME_API_URL` in `backend.json`, the app runs local-only: accounts, cloud sync and server weather alerts are unavailable.

## System relationship

```mermaid
flowchart LR
  App[TimeMe Flutter app]
  Local[(SharedPreferences local cache)]
  Secure[(Secure storage: refresh token)]
  Nginx[nginx: api-v1-timeme.itecony.net]
  API[timeme-api, Node on pm2]
  DB[(Postgres: timeme)]
  SMTP[SMTP mail server]
  Weather[Open-Meteo]
  FCM[Firebase Cloud Messaging]
  Device[Android, iOS, or Web device]
  OSM[OpenStreetMap tiles and Nominatim]
  Route[OpenStreetMap routing service]

  App <--> Local
  App <--> Secure
  App <-->|HTTPS JSON, bearer token| Nginx
  Nginx --> API
  API <--> DB
  API -->|6-digit codes| SMTP
  API -->|every 15 min: weather at opted-in locations| Weather
  API -->|weather-change notification| FCM
  FCM --> Device
  App -->|map tiles and place text| OSM
  App -->|route coordinates| Route
  App -->|foreground weather query| Weather
```

The API is the only thing that talks to the database. Firebase is used only to deliver push notifications. OpenStreetMap, its geocoder and routing service, and Open-Meteo are third-party APIs called directly by the app.

## API inventory

All endpoints take and return JSON. Errors look like `{"error": "<code>", "message": "<text for users>"}`. Endpoints under `/v1/me` need `Authorization: Bearer <access token>` and only ever touch the signed-in user's rows.

### Accounts: `/v1/auth/*`

| Endpoint | Purpose |
|---|---|
| `POST /v1/auth/signup` `{email, password, display_name}` | Creates the account. With SMTP configured it answers `{status: "verification_required"}` and emails a code; without SMTP it answers `{status: "signed_in", session}`. |
| `POST /v1/auth/verify-email` `{email, code}` | Confirms the email with the 6-digit code; returns a session. |
| `POST /v1/auth/resend-code` `{email}` | Sends a new verification code. Always `202`. |
| `POST /v1/auth/login` `{email, password}` | Returns a session. `403 email_not_verified` (and a fresh code) if the email isn't confirmed yet. |
| `POST /v1/auth/password/forgot` `{email}` | Emails a reset code. Always `202`, so it doesn't reveal which emails exist. `503` without SMTP. |
| `POST /v1/auth/password/reset` `{email, code, password}` | Sets the new password, signs out every other device, returns a session. |
| `POST /v1/auth/password/change` `{current_password, password}` | Signed-in password change; other devices are signed out. |
| `POST /v1/auth/refresh` `{refresh_token}` | Swaps a refresh token for a new pair. Each refresh token works once. |
| `POST /v1/auth/logout` `{refresh_token}` | Ends that session. |
| `GET /v1/auth/user` | The signed-in user. |

A session is `{access_token, refresh_token, expires_in, user: {id, email, email_verified}}`. Access tokens are HS256 JWTs valid for 15 minutes. Refresh tokens are random, valid for 60 days, and stored server-side only as SHA-256 hashes. Passwords are hashed with scrypt. Codes expire after 15 minutes and stop working after 5 wrong guesses. Sign-in, sign-up and code endpoints are limited to 10 requests per minute per IP address; everything else to 300.

### Account data: `/v1/me/*`

| Endpoint | Purpose |
|---|---|
| `GET` / `PUT /v1/me/profile` | Display name and daily goal. |
| `GET /v1/me/data` | The cloud copy: `{trips, active_trip, settings, selected_mode}`, newest trip first; `{data: null}` for a new account. |
| `PUT /v1/me/data` | Replaces the cloud copy with the app's. Trips missing from the upload are deleted; unchanged trips aren't rewritten. |
| `PUT /v1/me/weather-location` `{enabled, latitude, longitude}` | Latest location for server weather alerts; `enabled: false` clears it. |
| `PUT` / `DELETE /v1/me/push-devices` | Registers this device's FCM token / removes all of the account's tokens. |
| `GET /v1/me/export` | Everything stored about the account, as a JSON download. |
| `DELETE /v1/me` | Deletes the account; foreign keys remove every related row. |
| `GET /v1/health` | Liveness check (also checks the database). |

### Server weather alerts

Inside the API process, every 15 minutes. For each user with weather alerts on and a location less than two hours old, it fetches current weather from Open-Meteo. If the weather changed meaningfully since the last check, it sends a push through FCM. Change means a new weather code, rain starting or stopping, a 5 °C swing or 20 km/h more wind. Tokens that FCM reports as invalid are deleted. The job is off until the Firebase service account is set in the server's `.env`.

### Third-party APIs called by the app

- **Open-Meteo** `GET https://api.open-meteo.com/v1/forecast`: current weather while the app is open.
- **OpenStreetMap tiles** `https://tile.openstreetmap.org/{z}/{x}/{y}.png`: the map. Needs attribution.
- **Nominatim** `GET https://nominatim.openstreetmap.org/search`: place search. Sends the typed text.
- **routing.openstreetmap.de** `GET /routed-{foot,bike,car}/route/v1/driving/{coordinates}`: routes and free-flow ETAs. Walking, cycling and car/Okada/bus map to foot, bike and car.

## Data storage and sync

### On the device

`SharedPreferences` keeps trips, active trip, settings, profile and transport selection. Local writes happen first; if the API is unreachable the app keeps working and reports a sync problem. The refresh token and the user's id and email are kept in platform secure storage (`flutter_secure_storage`). The access token lives only in memory.

### Postgres tables ([`server/migrations/`](../server/migrations/))

- `users`: id, email (unique, case-insensitive), scrypt password hash, verification time.
- `sessions`: hashed refresh tokens with expiry and user agent.
- `auth_codes`: one pending code per user and purpose, hashed, with an attempt counter.
- `profiles`: display name and daily goal.
- `user_data`: active trip, settings, selected mode, weather-alert state and latest location.
- `trips`: one row per trip. `data` holds the app's trip JSON unchanged. Mode, start/end time, duration and start/end coordinates are copied into columns so trips can be queried and aggregated (roadmap step 8).
- `push_devices`: FCM token and platform per device.

After a new account is created, existing local trips are uploaded. When signing in to an account with cloud data, the app merges local and cloud trips (cloud wins on duplicate ids). Settings and profile come from the cloud.

## Weather location and notification privacy

Remote weather alerts require a signed-in user to turn on **Weather change alerts**, allow notifications and register an FCM token. While on, the app sends its latest location at most every 15 minutes, never a continuous trail. The server ignores locations older than two hours. Turning alerts off clears the stored location and last weather snapshot, and removes the account's push tokens. Deleting the account removes everything.

## Code

- `lib/backend.dart`: `TimeMeBackend`, the API client: session storage and refresh, accounts, sync, export/delete. Also `FirebaseSetup`.
- `server/src/`: the API (Fastify on Node 22, `pg`). `routes/auth.ts`, `routes/me.ts`, `weather.ts`, `fcm.ts`, `mail.ts`.
- `server/migrations/*.sql`: schema; applied in order by `npm run migrate`. Never edit an applied file: add a new one.
- `server/test/`: unit tests, plus end-to-end API tests that need a `_test` Postgres database (`TEST_DATABASE_URL`).
- `server/deploy/`: VPS setup and deploy scripts, nginx site and pm2 config (see `server/README.md`).
- `backend.json.example`: client configuration template. Copy to the ignored `backend.json`.

## Configuration

**App** (`backend.json`, public values only): `TIMEME_API_URL`, and the Firebase app options for push.

**Server** (`/home/deploy/apps/TimeMe/shared/.env` on the VPS, readable by `deploy` only, never committed):

- `DATABASE_URL`, `JWT_SECRET`, `HOST`, `PORT`, `CORS_ORIGINS`
- `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASSWORD`, `MAIL_FROM`: until set, sign-up skips email verification and password reset is unavailable.
- `FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY`: until set, server weather alerts are off.

## APIs deliberately left direct

Map tiles, search, routing and foreground weather go straight from the app to their providers. TimeMe doesn't proxy, cache or rate-limit them. If a provider later needs a private API key (for example a traffic-aware routing service), put that call behind the TimeMe API so the key never ships in the app.
