# TimeMe — CLAUDE.md

## Product vision (read this first)

**TimeMe tells a user exactly how long it will take them to get from one place to another, right now** — accounting for real-time conditions that change travel time: traffic, weather, road events/incidents, time of day, and the user's own travel habits.

Primary market: Nigerian cities (e.g. Lagos). Transport modes include walking, cycling, car, **Okada** (motorcycle taxi) and bus — informal transport matters as much as cars.

The product has two halves:

1. **Measure** — record real door-to-door travel times accurately (manual + automatic tracking). *Mostly built.*
2. **Predict** — before a trip, estimate the travel time for A → B under current conditions, and explain what is adding delay. *This is the core of the product and is largely not built yet.*

### Decision filter for every change
Before building something, ask: **does this make TimeMe's travel-time estimate more accurate, more real-time, or more trustworthy?**
- Yes → prioritise it.
- It collects data that future predictions need → prioritise it.
- Neither (cosmetic, side features) → only do it when explicitly asked; don't expand it on your own.

## Current state vs. the vision

| Capability | Status |
|---|---|
| Manual trip timing (start / lap / stop, GPS start & end) | ✅ Built |
| Automatic trip detection (GPS + accelerometer + gyroscope) | ✅ Built |
| Trip history, analytics (totals, 7-day chart), export | ✅ Built |
| Route search + ETAs | ⚠️ OSRM free-flow only — **no traffic**, no personal history |
| Weather | ⚠️ Fetched, but used only for "weather changed" notifications — **not in estimates** |
| Conditions stored with each trip (weather, time-of-day, path, place names) | ❌ Missing |
| Recognising repeated journeys (Home → Work) | ❌ Missing |
| Personal travel-time prediction | ❌ Missing |
| Live traffic / incidents / events | ❌ Missing |
| Crowd (multi-user) estimates | ❌ Missing — trips are now one row each in the server's `trips` table, but nothing aggregates them yet |
| Departure planning ("leave by 7:40") | ❌ Missing |

## Roadmap (work in this order unless told otherwise)

1. **Capture conditions with every trip.** Extend `Trip`/`ActiveTrip` with: weather snapshot at start (code, temp, precipitation, wind), local hour + weekday, a sampled GPS breadcrumb path, origin/destination labels, and the planned route ETA (when started from a route) so actual vs. predicted can be compared. Keep `fromJson` backward-compatible with old trips (all new fields nullable).
2. **Stop deleting history.** `_pruneTrips` forces 1-day retention for signed-out users — this destroys prediction data. Remove that rule (respect only the user's chosen `retentionDays`).
3. **Recognise repeated journeys.** Cluster trips by start/end proximity (~200 m) into named routes.
4. **Personal estimate.** For a chosen A → B + mode, show median and range of the user's past trips, filtered/weighted by time-of-day, weekday and weather. Start with plain statistics; no ML until there's data to justify it.
5. **Live traffic.** OSRM has no traffic. Evaluate traffic-aware routing providers (Google Routes, TomTom, HERE, Mapbox) for Nigerian coverage and cost. API keys must live server-side (a proxy endpoint in the TimeMe API, `server/`), never in the app.
6. **Weather → delay.** Learn each user's slowdown per mode in rain/heat from their history and apply it to the current forecast.
7. **Incidents & events.** Traffic-incident feed + in-app user reports (road blocked, flooding, checkpoint, go-slow).
8. **Crowd estimates.** Trips are already stored one per row in the server's `trips` table (with mode, times and start/end coordinates as columns). Build anonymised cross-user aggregation on top of it.
9. **Planning UX.** Show "≈ 42 min (usually 35 — +5 rain, +2 traffic)", "leave by" times, and alerts when conditions change a planned trip's ETA.

Every estimate shown to users should say what it's based on and how confident it is. Never present a free-flow OSRM ETA as if it accounts for traffic.

## Tech stack

- **Flutter** (Dart SDK ≥3.12, Flutter ≥3.44), Material 3. Targets: Android (primary), iOS, Web.
- Local storage: `shared_preferences` (JSON under keys `timeme.*.v1`).
- Maps: `flutter_map` + OpenStreetMap tiles. Geocoding: Nominatim. Routing: `routing.openstreetmap.de` (OSRM; profiles `foot`, `bike`, `car`). Weather: Open-Meteo.
- Location/sensors: `geolocator`, `sensors_plus`. Notifications: `flutter_local_notifications`, `firebase_messaging`. Android floating map: `flutter_overlay_window`.
- Backend: **TimeMe API** in [server/](server/) — Node 22 + Fastify + Postgres 12, self-hosted on the itecony VPS at `https://api-v1-timeme.itecony.net` (pm2 + nginx). Own auth (scrypt passwords, JWT access + rotating refresh tokens, 6-digit email codes). Push: Firebase Cloud Messaging. App session in `flutter_secure_storage`.

## Code map

- [lib/main.dart](lib/main.dart) — almost the entire app (~5.7k lines): models (`Trip`, `ActiveTrip`, `AppSettings`, `PointData`), `_TimeMeHomeState` (all app state, tracking, auto-detection, sync, weather), and all pages (`_MapPage`, `_AnalyticsPage`, `_SettingsPage`, …).
  - Auto-detection logic: `_processLocation`, `_checkAutomaticStop`.
  - Routing / search: `_MapPage._searchPlaces`, `_loadRoutes`, `_fetchRoutesForProfile`.
  - Weather: `_refreshWeather`.
  - Cloud sync: `_activateAccount` (merge on sign-in), `_syncCloud` (serialised full-snapshot upload).
- [lib/backend.dart](lib/backend.dart) — `TimeMeBackend` (HTTP client for the TimeMe API: session storage/refresh, accounts, sync, export/delete) and `FirebaseSetup`.
- [lib/pages/splash_page.dart](lib/pages/splash_page.dart) — 4-second "Welcome to TimeMe. Don't Just Travel." splash shown over the app at start.
- [lib/services/app_icon.dart](lib/services/app_icon.dart) + `MainActivity.kt` — Android launcher icon and launch screen follow the app's light/dark mode (two `activity-alias` launcher entries, swapped when the user leaves the app).
- [tool/app_icon/generate_app_icons.py](tool/app_icon/generate_app_icons.py) — generates every app icon (Android, iOS, web, notification) from one logo definition. Edit the logo there and re-run it; don't hand-edit the generated files.
- [android/app/src/main/kotlin/com/example/timeme/MainActivity.kt](android/app/src/main/kotlin/com/example/timeme/MainActivity.kt) — native TTS method channel `com.example.timeme/navigation-speech` for voice directions.
- [server/](server/) — the TimeMe API. `src/routes/auth.ts` (sign-up, codes, sessions), `src/routes/me.ts` (profile, sync, weather location, push devices, export, delete), `src/weather.ts` (15-minute weather-alert job), `migrations/*.sql` (schema), `test/`, `deploy/` (VPS setup/deploy scripts, nginx, pm2). See [server/README.md](server/README.md).
- [docs/BACKEND_AND_APIS.md](docs/BACKEND_AND_APIS.md) — backend/API overview.

### Structure direction
`main.dart` is too large. When adding prediction features, put new code in new files instead of growing `main.dart`, e.g.:
- `lib/models/` — trip, conditions, route/journey models
- `lib/services/` — weather, routing, traffic, prediction, storage
- `lib/prediction/` — journey clustering + estimate logic (pure Dart, no Flutter imports, so it is unit-testable)

Move existing code out of `main.dart` opportunistically when touching it, in focused commits — not as a giant refactor mixed with feature work.

## Commands

Run from `timeme3-app/`:

```powershell
flutter pub get
flutter analyze
flutter test                      # tests live under test/
flutter run -d <device-id> --dart-define-from-file=backend.json
flutter run -d edge --web-port=8080 --dart-define-from-file=backend.json
flutter build apk --debug
```

Backend, from `server/`: `npm ci`, `npm run typecheck`, `npm test` (end-to-end tests need `TEST_DATABASE_URL` pointing at a `_test` database), `npm run migrate`, `npm start`. Deploy on the VPS with `deploy/deploy.sh`.

The app runs without `backend.json`; account/cloud features are then disabled. Copy `backend.json.example` to set it up.

CI: `.github/workflows/android-apk.yml` at the repo root builds this app's debug APK on pushes to `main`. It runs without `backend.json`, so that APK has account/cloud features disabled.

## Rules

- **Secrets:** `backend.json`, `google-services.json`, `GoogleService-Info.plist` and `server/.env` are gitignored — never commit them. The app holds only public config (`TIMEME_API_URL`, Firebase app options). Database password, JWT secret, SMTP and FCM credentials, and any paid traffic/routing API keys live only in the server's `.env` on the VPS (`/home/deploy/apps/TimeMe/shared/.env`).
- **Privacy:** location data is sensitive. Store only what predictions need, keep every `/v1/me` query filtered by the signed-in user's id, anonymise before any cross-user aggregation, and keep account export/delete covering every new table/column. Turning a feature off must clear its stored location data (as weather alerts already do).
- **Backward compatibility:** stored trips live on users' devices and in the cloud. New model fields must be optional in `fromJson`; never rename or remove existing JSON keys without a migration.
- **Schema changes:** add a new numbered file in `server/migrations/` (applied by `npm run migrate`); never edit an applied one. Every new per-user table gets `user_id ... references users (id) on delete cascade` so account deletion still removes everything, and must be added to `/v1/me/export`.
- **External APIs:** keep request timeouts, handle failures gracefully (the app must still work offline/without a provider), send a `User-Agent`, and respect Nominatim/OSRM public-server usage policies (low volume, no bulk requests). Plan to move to a hosted/paid provider before scale.
- **Tests:** prediction, clustering, and auto-detection logic must have unit tests. Keep that logic in pure Dart so it can be tested without devices.
- **Testing on device:** follow [../TESTER_GUIDE.md](../TESTER_GUIDE.md); extend it when adding user-facing features.

## Known issues

- Signed-out users' trips are pruned after 24 h (`_pruneTrips`) — conflicts with the vision; fix in roadmap step 2.
- Colours and fonts follow the Teal & Sand brand. Colours that change with light/dark mode are palette getters in `main.dart` (`_paper`, `_ink`, `_accent`, `_hero`, `_onChrome`, …) backed by `lib/theme/app_palette.dart`; the welcome screen, sign-up screen and Android floating window use fixed `BrandColors`. Fonts (Oswald, Noto Serif Display ExtraCondensed, Noto Serif) are bundled in `assets/fonts/` with roles in `lib/theme/app_fonts.dart`. Use these rather than new hard-coded colours or font names. Norwester (brand logo face) is not bundled until its licence is confirmed; Oswald capitals stand in.
- Settings rows for Location and Microphone have no actions. The Terms/Privacy/Website groups were removed until real pages exist.
- Google/Apple sign-in are hidden: the TimeMe API doesn't support them yet. Email verification and password reset need SMTP settings in the server's `.env`; until then sign-up skips verification and reset returns 503.
- `_AccountPage` widget is defined but never used.
- Bus and Okada are routed with the car profile; bus ignores stops/schedules.
- Cloud sync uploads the full trip array on every change (last write wins across devices).
- Placeholder IDs: Android package `com.example.timeme`; Firebase config placeholders in `web/firebase-messaging-sw.js`.
