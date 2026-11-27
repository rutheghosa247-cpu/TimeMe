# TimeMe

TimeMe is a Flutter app for measuring travel time between locations. Trip history, settings, and the optional profile are saved locally on the device.

## Flutter setup

Install Flutter and the platform toolchains for Android, iOS, or web. From this directory:

```powershell
flutter pub get
flutter run
```

Android and iOS project folders are included. The main app is Flutter, and its entry point is `lib/main.dart`.

## Visual palette

TimeMe uses navy `#061A39` and white `#FFFFFF` surfaces, green `#56CC33` and red `#D22F2F` trip markers, gold `#FFC24B` and `#FFC146` highlights, muted blue-gray `#94A7BF`, blue `#6BA6FC`, and orange `#FD9C50`.

## Features

- Show the live OpenStreetMap and trip controls together on the main screen.
- Select Walking, Cycling, Okada, or Bus from the transport dropdown. Each mode has its own icon.
- Start and stop manual trips, with elapsed time and saved start and end locations.
- Use accelerometer and gyroscope signals together with GPS movement for automatic trip detection. Configure the 3, 5, or 10 minute auto-stop period.
- Open a draggable Android floating map above other apps. TimeMe asks for Android's display-over-other-apps permission when the feature is first used.
- Opt in to weather change alerts. The app checks current conditions near the device and shows the weather on the map.
- Review trip history, weekly totals, and analytics; configure duration units and data retention; edit a local profile; export or delete trip records.
- Search OpenStreetMap places and view approximate route estimates. Route estimates are informational and do not provide turn-by-turn navigation.

## Location, weather, and privacy

Location permission is requested when a location feature is used. Automatic tracking needs background location permission. Android uses a foreground location notification while tracking; iOS has the location background mode enabled. Mobile operating systems can still restrict updates, especially after the user force-quits the app. GPS movement remains the fallback when motion sensors are unavailable.

Weather alerts are off by default. When enabled, TimeMe sends the current coordinates to Open-Meteo about every 15 minutes while the app is running. Place searches send the search text to OpenStreetMap's geocoder; route requests send origin and destination coordinates to the routing service. Map tiles, geocoding, route estimates, and weather updates use HTTPS and require internet access. Android cleartext traffic and arbitrary iOS loads are disabled. Trip timing and saved history remain on device.
