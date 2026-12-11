# TimeMe Flutter app

TimeMe tracks trips locally and can sync an authenticated account to Supabase. Email/password authentication, cloud backups, account export/deletion, and scheduled weather notifications are supported by the backend setup in `supabase/`.

## Run the app

1. Copy `backend.json.example` to `backend.json` and fill in the public Supabase and Firebase app configuration. `backend.json` is ignored by Git.
2. Run `flutter pub get`.
3. Run the app with the local configuration file:

   ```powershell
   flutter run -d edge --web-port=8080 --dart-define-from-file=backend.json
   ```

For Android or iOS, replace `edge` with the Flutter device ID. The app still starts without configuration, but account features remain unavailable and weather notifications stay local-only.

## Configure Supabase

Create a Supabase project, enable email/password authentication, and configure email confirmation and password reset email templates. Add the app redirects to Authentication URL Configuration:

- `timeme://login-callback/` for Android and iOS
- Your web app origin, such as `http://localhost:8080`, for local web development

Then link the project and deploy the migration and account functions:

```powershell
supabase login
supabase link --project-ref <project-ref>
supabase db push
supabase functions deploy export-my-data
supabase functions deploy delete-my-account
supabase functions deploy weather-alerts --no-verify-jwt
```

Copy the project URL and publishable key from the Supabase dashboard into `backend.json`. Never put the service role key in the Flutter app.

The database migration enables row-level security for profiles, trips/settings snapshots, and push-device tokens. Account export and deletion functions verify the caller's session before using server privileges. The weather function accepts only a shared cron secret and uses the server-side service role key.

## Configure remote weather notifications

1. Create a Firebase project with Android, iOS, and/or Web apps. Copy its public app options into `backend.json`.
2. For Web Push, copy the same public Firebase config into `web/firebase-messaging-sw.js` and add the Web Push VAPID key to `backend.json`.
3. For iOS, enable Push Notifications for the app and upload an APNs authentication key to Firebase.
4. In Supabase Edge Function secrets, set `FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY`, and a long random `CRON_SECRET`.
5. In Supabase Vault, store the project URL as `timeme_project_url` and the exact same cron secret as `timeme_weather_cron_secret`.
6. Run `supabase/schedules/weather-alerts.sql` in the Supabase SQL editor to schedule the 15-minute check.

Remote weather alerts require a signed-in account, an enabled weather-alert setting, a registered push token, and a recent device location. TimeMe sends only the most recent location, at most once every 15 minutes while it changes materially. The server ignores locations older than two hours. Turning alerts off clears the saved coordinates and push tokens. Android and iOS local notifications continue to work without Firebase, but cannot alert while the app is closed.

## API and backend overview

See [`docs/BACKEND_AND_APIS.md`](docs/BACKEND_AND_APIS.md) for the system diagram, API inventory, stored data, privacy behavior, setup dependencies, and backend responsibilities. A PDF copy is provided at [`docs/BACKEND_AND_APIS.pdf`](docs/BACKEND_AND_APIS.pdf).

## Features

- Live OpenStreetMap with trip controls and location search.
- Walking, cycling, car/Okada, and bus trip modes.
- Manual and automatic trip tracking, trip history, analytics, and reports.
- Optional weather change alerts and Android floating map.
- Local-first operation with optional Supabase account sync.

Location, map tiles, geocoding, routing, and weather use HTTPS. Trip and account data are stored on-device while signed out. Signed-in account data sync to Supabase under per-user database policies.
