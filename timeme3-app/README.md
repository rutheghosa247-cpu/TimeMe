# TimeMe Flutter app

TimeMe tracks trips on the device and can sync them to a TimeMe account. Accounts, cloud sync, account export/deletion and server weather alerts are provided by TimeMe's own API in [`server/`](server/), hosted at `https://api-v1-timeme.itecony.net` on Postgres.

## Run the app

1. Copy `backend.json.example` to `backend.json`. Keep `TIMEME_API_URL` and fill in the public Firebase app options if you need push notifications. `backend.json` is ignored by Git.
2. Run `flutter pub get`.
3. Run the app with the configuration file:

   ```powershell
   flutter run -d edge --web-port=8080 --dart-define-from-file=backend.json
   ```

For Android or iOS, replace `edge` with the Flutter device ID. Without `backend.json` the app still runs, but accounts are unavailable and weather notifications are local only.

## Backend

The API, its database schema, tests and VPS deployment are in [`server/`](server/); see [`server/README.md`](server/README.md). Endpoints, stored data and privacy behaviour are described in [`docs/BACKEND_AND_APIS.md`](docs/BACKEND_AND_APIS.md).

Email verification and password reset use 6-digit codes sent by email. They need SMTP settings in the server's `.env`. Until those are set, new accounts are signed in without verification and password reset is unavailable.

## Remote weather notifications

1. Create a Firebase project with Android, iOS and/or Web apps. Copy its public app options into `backend.json`.
2. For Web Push, copy the same public Firebase config into `web/firebase-messaging-sw.js` and add the Web Push VAPID key to `backend.json`.
3. For iOS, enable Push Notifications for the app and upload an APNs authentication key to Firebase.
4. Put a Firebase service account (`FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY`) in the server's `.env` and redeploy. The API then checks the weather every 15 minutes.

Remote alerts need a signed-in account, weather alerts turned on, a registered push token and a recent device location. TimeMe sends only the latest location, at most every 15 minutes. The server ignores locations older than two hours. Turning alerts off clears the stored location and push tokens. Without Firebase, Android and iOS still show local notifications while the app is running.

## Features

- Live OpenStreetMap with trip controls and location search.
- Walking, cycling, car/Okada and bus trip modes.
- Manual and automatic trip tracking, trip history, analytics and reports.
- Optional weather change alerts and Android floating map.
- Local-first operation with optional account sync.

Location, map tiles, geocoding, routing, weather and the TimeMe API all use HTTPS. Trips stay on the device while signed out. Signed-in accounts sync to the TimeMe API, which only ever returns a user's own data.
