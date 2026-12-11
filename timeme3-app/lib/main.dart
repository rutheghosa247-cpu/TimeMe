// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backend.dart';
import 'models/active_trip.dart';
import 'models/app_settings.dart';
import 'models/point_data.dart';
import 'models/transport_modes.dart';
import 'models/trip.dart';
import 'pages/privacy_pages.dart';
import 'pages/export_sheet.dart';
import 'pages/sign_up_page.dart';
import 'pages/splash_page.dart';
import 'services/app_icon.dart';
import 'services/clock_guard.dart';
import 'services/gps_watchdog.dart';
import 'services/movement.dart';
import 'services/system_log.dart';
import 'services/trip_store.dart';
import 'services/trip_validation.dart';
import 'theme/app_fonts.dart';
import 'theme/app_palette.dart';

// Theme-aware colours: these follow light/dark mode (see theme/app_palette.dart).
Color get _paper => AppTheme.palette.page;
Color get _white => AppTheme.palette.card;
Color get _ink => AppTheme.palette.text;
Color get _forest => AppTheme.palette.textSoft;
Color get _muted => AppTheme.palette.muted;
Color get _line => AppTheme.palette.line;
Color get _focusGreen => AppTheme.palette.text;
Color get _panelCream => AppTheme.palette.panel;
// App background behind every page, and text drawn straight on it.
Color get _chromeTop => AppTheme.palette.chromeTop;
Color get _onChrome => AppTheme.palette.onChrome;
Color get _onChromeMuted => AppTheme.palette.onChromeMuted;
LinearGradient get _appGradient => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        AppTheme.palette.chromeTop,
        AppTheme.palette.chromeMid,
        AppTheme.palette.chromeTop,
      ],
      stops: const [0, 0.52, 1],
    );
Color get _chromeGlow => AppTheme.palette.chromeGlow;
Color get _chromeGlowClear => AppTheme.palette.chromeGlow.withAlpha(0);
// Hero cards (home clock card, live trip card): Teal in light, Sand in dark.
Color get _hero => AppTheme.palette.hero;
Color get _onHero => AppTheme.palette.onHero;
Color get _heroMuted => AppTheme.palette.heroMuted;
Color get _heroAccent => AppTheme.palette.heroAccent;
Color get _heroLine => AppTheme.palette.heroLine;
// Actions and selection on pages and cards.
Color get _accent => AppTheme.palette.accent;
Color get _onAccent => AppTheme.palette.onAccent;
Color get _accentSoft => AppTheme.palette.accentSoft;
Color get _highlight => AppTheme.palette.highlight;
Color get _onHeroAccent =>
    AppTheme.palette.isDark ? BrandColors.white : const Color(0xFF13292B);
// Text fields inside hero cards.
Color get _heroField => AppTheme.palette.isDark
    ? const Color(0xFFF2EBD3)
    : BrandColors.tealDeep;
// Fixed colours: the same in both modes.
const _onRed = BrandColors.white;
const _red = Color(0xFFB23A2A);
const _softRed = Color(0x33B23A2A);
// Map lines and markers sit on light OpenStreetMap tiles in both modes.
const _mapTeal = BrandColors.teal;
const _locationBlue = Color(0xFF2F6DB0);
const _tripStartGreen = Color(0xFF2E7D1E);
const _tripEndRed = Color(0xFFB23A2A);
// The welcome screen and Android floating window are always deep teal.
const _welcomeBg = BrandColors.teal;
const _welcomePanel = BrandColors.tealDeep;
const _welcomeLine = Color(0xFF3B7C81);
const _welcomeText = BrandColors.white;
const _welcomeMuted = Color(0xFFDCE7E6);
const _overlayBg = BrandColors.tealNight;
const _overlayText = BrandColors.mist;
const _overlayMuted = Color(0xFF9DB3B4);
const _shadow = BrandColors.tealNight;

/// Status and navigation bar colours for the current palette.
void _applySystemBars() {
  final dark = AppTheme.palette.isDark;
  SystemChrome.setSystemUIOverlayStyle(
    (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: AppTheme.palette.chromeTop,
      systemNavigationBarColor: AppTheme.palette.chromeTop,
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    ),
  );
}

const _builtInTransportModes = builtInTransportModes;

String _normalizeTransportMode(String mode) => normalizeTransportMode(mode);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await TimeMeBackend.initialize();
  } catch (error) {
    debugPrint('TimeMe backend initialization failed: $error');
  }
  try {
    await FirebaseSetup.initialize();
  } catch (error) {
    debugPrint('TimeMe push notifications are not configured: $error');
  }
  await _initializeNotifications();
  await _restoreThemeMode();
  _applySystemBars();
  runApp(const TimeMeApp());
}

/// Applies the saved light/dark choice before the first frame, so the
/// splash screen opens in the right palette.
Future<void> _restoreThemeMode() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_TimeMeHomeState._settingsKey);
    if (raw == null) return;
    final json = jsonDecode(raw);
    if (json is Map<String, dynamic>) {
      AppTheme.mode.value = AppSettings.fromJson(json).themeMode;
    }
  } catch (_) {
    // Unreadable settings: start in the default look; loading reports it.
  }
}

final _notifications = FlutterLocalNotificationsPlugin();

Future<void> _initializeNotifications() async {
  try {
    await _notifications.initialize(
      settings: const InitializationSettings(
        // White status-bar version of the logo; the launcher icon is an
        // adaptive icon, which Android can't use in the status bar.
        android: AndroidInitializationSettings('@drawable/ic_stat_timeme'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
  } catch (_) {
    // Keep the app usable on platforms without a notification implementation.
  }
}

Future<bool> _requestNotificationPermission() async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return await _notifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission() ??
        false;
  }
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return await _notifications
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: false, sound: true) ??
        false;
  }
  return false;
}

Future<bool> _notificationsAreEnabled() async {
  try {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _notifications
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.areNotificationsEnabled() ??
          false;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final permissions = await _notifications
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.checkPermissions();
      return permissions?.isEnabled == true &&
          permissions?.isAlertEnabled == true;
    }
  } catch (_) {
    return false;
  }
  return false;
}

Future<void> _openNotificationSettings() async {
  try {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.openAppNotificationSettings();
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _notifications
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.openAppNotificationSettings();
    }
  } catch (_) {
    // The user can enable notifications from the system settings app.
  }
}

Future<void> _showNotification(String title, String body,
    {int id = 1001}) async {
  try {
    await _notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'timeme_updates',
          'TimeMe updates',
          channelDescription: 'Trip tracking and weather updates',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  } catch (_) {
    // Notification permission may be revoked while TimeMe is running.
  }
}

@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: _FloatingMapOverlay(),
  ));
}

class _WeatherSnapshot {
  const _WeatherSnapshot({
    required this.code,
    required this.temperatureC,
    required this.precipitationMm,
    required this.windKmh,
  });

  final int code;
  final double temperatureC;
  final double precipitationMm;
  final double windKmh;
}

class _MapPlace {
  const _MapPlace({
    required this.name,
    required this.address,
    required this.point,
  });

  final String name;
  final String address;
  final PointData point;
}

class _MapRoute {
  const _MapRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    this.steps = const [],
  });

  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final List<_RouteStep> steps;
}

class _RouteStep {
  const _RouteStep({
    required this.instruction,
    required this.maneuverPoint,
    required this.distanceMeters,
  });

  final String instruction;
  final LatLng maneuverPoint;
  final double distanceMeters;
}

String _buildRouteInstruction(String type, String? modifier, String road) {
  final direction =
      modifier == 'uturn' ? 'a U-turn' : modifier?.replaceAll('_', ' ');
  final target = road.isEmpty ? 'the road' : road;
  return switch (type) {
    'depart' =>
      direction == null ? 'Start on $target' : 'Head $direction on $target',
    'arrive' => 'You have arrived at your destination',
    'roundabout' || 'rotary' => direction == null
        ? 'Enter the roundabout and continue on $target'
        : 'Enter the roundabout and take the $direction exit onto $target',
    'merge' => direction == null
        ? 'Merge onto $target'
        : 'Merge $direction onto $target',
    'fork' ||
    'turn' ||
    'end of road' ||
    'on ramp' ||
    'off ramp' ||
    'new name' =>
      direction == null
          ? 'Continue on $target'
          : direction == 'a U-turn'
              ? 'Make a U-turn onto $target'
              : 'Turn $direction onto $target',
    'continue' => 'Continue on $target',
    'u turn' || 'u_turn' => 'Make a U-turn onto $target',
    _ => direction == null
        ? 'Continue on $target'
        : 'Continue $direction on $target',
  };
}

class _RouteResult {
  const _RouteResult({this.routes = const [], this.error});

  final List<_MapRoute> routes;
  final String? error;
}

class _ModeRouteOptions {
  const _ModeRouteOptions({
    required this.mode,
    required this.routes,
    this.error,
  });

  final String mode;
  final List<_MapRoute> routes;
  final String? error;
}

class TimeMeApp extends StatefulWidget {
  const TimeMeApp({super.key});

  @override
  State<TimeMeApp> createState() => _TimeMeAppState();
}

class _TimeMeAppState extends State<TimeMeApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppTheme.mode.addListener(_applyTheme);
    AppTheme.resolve(_platformBrightness);
    unawaited(AppIcon.follow(dark: AppTheme.palette.isDark));
    _applySystemBars();
  }

  @override
  void dispose() {
    AppTheme.mode.removeListener(_applyTheme);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _applyTheme();

  Brightness get _platformBrightness =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  void _applyTheme() {
    final changed = AppTheme.resolve(_platformBrightness);
    // The launcher icon follows the app's theme (lighter in light mode,
    // darker in dark mode); it switches when the user leaves the app.
    unawaited(AppIcon.follow(dark: AppTheme.palette.isDark));
    if (!changed || !mounted) return;
    _applySystemBars();
    setState(() {});
    // Most widgets read palette colours directly rather than through
    // Theme.of, so mark the whole tree dirty to repaint them.
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
          useMaterial3: true,
          brightness: AppTheme.palette.brightness,
          scaffoldBackgroundColor: _chromeTop,
          colorScheme: ColorScheme(
            brightness: AppTheme.palette.brightness,
            primary: _accent,
            onPrimary: _onAccent,
            primaryContainer: _highlight,
            onPrimaryContainer: _ink,
            secondary: _accent,
            onSecondary: _onAccent,
            secondaryContainer: _paper,
            onSecondaryContainer: _ink,
            tertiary: _forest,
            onTertiary: _paper,
            tertiaryContainer: _paper,
            onTertiaryContainer: _ink,
            error: _red,
            onError: _onRed,
            surface: _paper,
            onSurface: _ink,
            onSurfaceVariant: _ink,
            outline: _forest,
            outlineVariant: _line,
            surfaceContainerHighest: _highlight,
            surfaceContainerHigh: _highlight,
            surfaceContainer: _paper,
            surfaceContainerLow: _paper,
            surfaceContainerLowest: _paper,
            shadow: _shadow,
            scrim: _shadow,
            inverseSurface: _ink,
            onInverseSurface: _paper,
            inversePrimary: _forest,
          ),
          fontFamily: AppFonts.body,
        );
    return MaterialApp(
      title: 'TimeMe',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: AppFonts.apply(base.textTheme),
        primaryTextTheme: AppFonts.apply(base.primaryTextTheme),
      ),
      // "Welcome to TimeMe. Don't Just Travel." for 4 seconds, then the app.
      home: const SplashGate(child: TimeMeHome()),
    );
  }
}

class TimeMeHome extends StatefulWidget {
  const TimeMeHome({super.key});

  @override
  State<TimeMeHome> createState() => _TimeMeHomeState();
}

class _TimeMeHomeState extends State<TimeMeHome> with WidgetsBindingObserver {
  static const _tripsKey = 'timeme.trips.v1';
  static const _settingsKey = 'timeme.settings.v1';
  static const _profileKey = 'timeme.profile.v1';
  static const _accountKey = 'timeme.account.v1';
  static const _activeKey = 'timeme.active-trip.v1';
  static const _transportModesKey = 'timeme.transport-modes.v2';
  static const _selectedModeKey = 'timeme.selected-mode.v1';
  static const _retentionRunKey = 'timeme.retention-last-run.v1';

  int _tab = 0;
  String _selectedMode = 'walking';
  bool _modeSelectionMade = false;
  List<Trip> _trips = [];
  List<String> _transportModes = List.of(_builtInTransportModes);
  AppSettings _settings = const AppSettings();
  ActiveTrip? _active;
  PointData? _current;
  String _name = '';
  bool _busy = false;
  bool _finishingTrip = false;
  bool _loaded = false;
  bool _showWelcome = true;
  bool _liveMapOnly = false;
  bool _isSignedUp = false;
  String? _authUserId;
  String? _accountLoadingId;
  String _accountEmail = '';
  int _goalMinutes = 30;
  Future<void> _cloudSyncQueue = Future<void>.value();
  int _now = DateTime.now().millisecondsSinceEpoch;

  /// When the user tapped Stop; freezes the trip timer while the trip saves.
  int? _stoppingAt;
  int? _stationarySince;
  int? _lastMotionAt;
  int? _lastRotationAt;
  int? _lastMovementAt;
  int? _lastAutoPointAt;
  int? _lastWeatherCheckAt;
  int? _lastCloudLocationAt;
  PointData? _lastAutoPoint;
  PointData? _autoCandidateStartPoint;
  int? _autoCandidateStartAt;
  double _autoCandidateDistance = 0;
  _WeatherSnapshot? _weather;
  bool _motionSensorAvailable = false;
  bool _motionDetected = false;
  bool _overlayOpen = false;
  bool _notificationsAllowed = false;
  TripStore? _store;
  SystemLog? _log;

  /// True once stored trips were read, so saving can't overwrite unread data.
  bool _tripsLoaded = false;
  String? _pendingLoadNotice;
  final ClockGuard _clockGuard = ClockGuard();
  GpsWatchdog? _gpsWatchdog;
  List<String> _lastTripWarnings = const [];
  Trip? _lastSavedTrip;

  /// True while the app is not in the foreground; GPS polls less often then.
  bool _inBackground = false;

  /// GPS speeds (km/h) seen during the current automatic trip, used to
  /// classify walking / cycling / car.
  final List<double> _autoSpeedsKmh = [];
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<UserAccelerometerEvent>? _motionSubscription;
  StreamSubscription<GyroscopeEvent>? _rotationSubscription;
  StreamSubscription<dynamic>? _overlayMessages;
  StreamSubscription<BackendSignedOut>? _authChanges;
  StreamSubscription<String>? _pushTokenChanges;
  StreamSubscription<RemoteMessage>? _foregroundMessages;
  Timer? _clock;
  Timer? _autoStopTimer;
  Timer? _weatherTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now().millisecondsSinceEpoch);
    });
    if (FirebaseSetup.initialized) {
      _pushTokenChanges = FirebaseMessaging.instance.onTokenRefresh.listen(
        (token) => unawaited(_storePushToken(token)),
      );
      _foregroundMessages = FirebaseMessaging.onMessage.listen((message) {
        final notification = message.notification;
        if (notification != null) {
          unawaited(_showNotification(
            notification.title ?? 'TimeMe update',
            notification.body ?? '',
            id: 1003,
          ));
        }
      });
    }
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _autoStopTimer?.cancel();
    _weatherTimer?.cancel();
    _positionSubscription?.cancel();
    _gpsWatchdog?.stop();
    _motionSubscription?.cancel();
    _rotationSubscription?.cancel();
    _overlayMessages?.cancel();
    _authChanges?.cancel();
    _pushTokenChanges?.cancel();
    _foregroundMessages?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
    final resumed = state == AppLifecycleState.resumed;
    if ((background || resumed) && background != _inBackground) {
      _inBackground = background;
      // Re-subscribe so the new polling interval takes effect. Permission was
      // already granted for the running stream, so no prompt is shown.
      if (_positionSubscription != null) unawaited(_listenForLocations());
    }
    if (resumed) unawaited(_maybeRunDailyRetention());
    if (resumed && _settings.weatherAlerts) {
      unawaited(_syncNotificationPermission());
    }
  }

  Future<void> _syncNotificationPermission() async {
    final allowed = await _notificationsAreEnabled();
    if (!mounted) return;
    final wasAllowed = _notificationsAllowed;
    setState(() => _notificationsAllowed = allowed);
    if (allowed && !wasAllowed && _current != null) {
      _lastWeatherCheckAt = null;
      unawaited(_refreshWeather(_current!));
    }
  }

  /// The session ended: signed out, account deleted, or expired on the server.
  void _handleSignedOut(BackendSignedOut event) {
    if (!mounted) return;
    setState(() {
      _isSignedUp = false;
      _authUserId = null;
      _accountEmail = '';
      _liveMapOnly = false;
      _showWelcome = true;
    });
    if (event.expired) {
      _notice('Your TimeMe session expired. Sign in again to keep syncing.');
    }
  }

  Future<void> _activateAccount(BackendUser user) async {
    if (_authUserId == user.id && _isSignedUp) return;
    if (_accountLoadingId == user.id) return;
    _accountLoadingId = user.id;
    try {
      final localTrips = List<Trip>.of(_trips);
      final localActiveTrip = _active;
      final profile = await TimeMeBackend.loadProfile(user.id);
      final snapshot = await TimeMeBackend.loadSnapshot(user.id);
      if (snapshot != null) {
        final rawTrips = snapshot['trips'];
        final cloud = decodeTrips(jsonEncode(rawTrips is List ? rawTrips : []));
        if (cloud.skippedCount > 0) {
          _log?.record(LogType.storage,
              'Skipped ${cloud.skippedCount} unreadable trips from the cloud copy.');
        }
        _trips = mergeTrips(cloud.trips, localTrips);
        final localSettings = _settings;
        final cloudSettings = snapshot['settings'];
        _settings = cloudSettings is Map
            ? AppSettings.fromJson(Map<String, dynamic>.from(cloudSettings))
            : localSettings;
        // Device-level consent choices are never downgraded by an older
        // cloud copy.
        _settings = _settings.copyWith(
          locationDisclosureAccepted: _settings.locationDisclosureAccepted ||
              localSettings.locationDisclosureAccepted,
          cloudSyncConsent:
              localSettings.cloudSyncConsent ?? _settings.cloudSyncConsent,
        );
        final active = snapshot['active_trip'];
        ActiveTrip? cloudActive;
        if (active is Map) {
          try {
            cloudActive =
                ActiveTrip.fromJson(Map<String, dynamic>.from(active));
          } catch (_) {
            cloudActive = null;
          }
        }
        _active = cloudActive ?? localActiveTrip;
        _selectedMode = _normalizeTransportMode(
          snapshot['selected_mode'] as String? ?? 'walking',
        );
      } else {
        await _saveCloudSnapshot(user.id);
      }
      if (profile != null) {
        _name = profile['display_name'] as String? ?? '';
        _goalMinutes = profile['goal_minutes'] as int? ?? 30;
      } else {
        await TimeMeBackend.saveProfile(
          userId: user.id,
          displayName: _name,
          goalMinutes: _goalMinutes,
        );
      }
      final hasLocalOnlyData = snapshot != null &&
          (_trips.length != (snapshot['trips'] as List<dynamic>? ?? []).length ||
              (snapshot['active_trip'] == null && localActiveTrip != null));
      _accountEmail = user.email;
      _authUserId = user.id;
      _isSignedUp = true;
      _showWelcome = false;
      _liveMapOnly = false;
      _tab = 0;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _tripsKey,
        jsonEncode(_trips.map((trip) => trip.toJson()).toList()),
      );
      await prefs.setString(_settingsKey, jsonEncode(_settings.toJson()));
      await prefs.setString(_selectedModeKey, _selectedMode);
      await prefs.setString(
        _profileKey,
        jsonEncode({'name': _name, 'goalMinutes': _goalMinutes}),
      );
      if (_active == null) {
        await prefs.remove(_activeKey);
      } else {
        await prefs.setString(_activeKey, jsonEncode(_active!.toJson()));
      }
      if (hasLocalOnlyData) await _saveCloudSnapshot(user.id);
      if (_settings.autoTracking || _active?.autoTracked == true) {
        _ensureAutoStopTimer();
      }
      if (_settings.weatherAlerts) {
        unawaited(_registerPushDevice());
        if (_current != null) _refreshWeatherAlertLocation(_current!);
      }
      if (mounted) setState(() {});
    } catch (error) {
      _authUserId = user.id;
      _accountEmail = user.email;
      _isSignedUp = true;
      if (mounted) {
        setState(() {});
        _notice('Signed in, but cloud data could not be loaded: $error');
      }
    } finally {
      _accountLoadingId = null;
    }
  }

  Future<void> _saveCloudSnapshot(String userId) =>
      TimeMeBackend.saveSnapshot(
        userId: userId,
        trips: _trips.map((trip) => trip.toJson()).toList(),
        settings: _settings.toJson(),
        activeTrip: _active?.toJson(),
        selectedMode: _selectedMode,
      );

  Future<void> _syncCloud() async {
    final userId = _authUserId;
    if (userId == null || !TimeMeBackend.isReady) return;
    final trips = _trips.map((trip) => trip.toJson()).toList();
    final settings = _settings.toJson();
    final activeTrip = _active?.toJson();
    final mode = _selectedMode;
    _cloudSyncQueue = _cloudSyncQueue
        .catchError((Object _) {})
        .then((_) => TimeMeBackend.saveSnapshot(
              userId: userId,
              trips: trips,
              settings: settings,
              activeTrip: activeTrip,
              selectedMode: mode,
            ));
    try {
      await _cloudSyncQueue;
    } catch (error) {
      if (mounted) _notice('Saved on this device. Cloud sync failed: $error');
    }
  }

  Future<void> _syncWeatherLocation(PointData point) async {
    final userId = _authUserId;
    if (userId == null) return;
    try {
      await TimeMeBackend.updateWeatherLocation(
        userId: userId,
        latitude: point.latitude,
        longitude: point.longitude,
        enabled: _settings.weatherAlerts,
      );
    } catch (error) {
      if (mounted) _notice('Could not sync weather alert location: $error');
    }
  }

  void _refreshWeatherAlertLocation(PointData point) {
    if (!_settings.weatherAlerts || _authUserId == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_lastCloudLocationAt != null &&
        now - _lastCloudLocationAt! < 15 * 60000) {
      return;
    }
    _lastCloudLocationAt = now;
    unawaited(_syncWeatherLocation(point));
  }

  Future<void> _storePushToken(String token) async {
    final userId = _authUserId;
    if (userId == null || !_settings.weatherAlerts || token.isEmpty) return;
    try {
      await TimeMeBackend.savePushToken(
        userId: userId,
        token: token,
        platform: kIsWeb
            ? 'web'
            : defaultTargetPlatform == TargetPlatform.iOS
                ? 'ios'
                : 'android',
      );
    } catch (error) {
      if (mounted) _notice('Could not register remote notifications: $error');
    }
  }

  Future<void> _registerPushDevice() async {
    if (!FirebaseSetup.initialized || !TimeMeBackend.isReady) return;
    try {
      final permission = await FirebaseMessaging.instance.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;
      if (kIsWeb) {
        await FirebaseMessaging.instance
            .getToken(vapidKey: FirebaseSetup.webVapidKey)
            .then((token) async {
          if (token != null) await _storePushToken(token);
        });
      } else {
        final token = await FirebaseMessaging.instance.getToken();
        if (token != null) await _storePushToken(token);
      }
    } catch (error) {
      if (mounted) {
        _notice('Remote alerts need Firebase app configuration: $error');
      }
    }
  }

  Future<void> _manageAccount() async {
    final user = TimeMeBackend.currentUser;
    if (user == null) {
      final choice = await SignUpChoicePage.show(context);
      if (choice == null || !mounted) return;
      if (!TimeMeBackend.isReady) {
        _notice(
          'Accounts are not set up in this build yet. Set TIMEME_API_URL in backend.json to enable them.',
        );
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (context) => _AuthenticationDialog(
          startWithSignIn: choice == SignUpChoice.signIn,
          onSignUp: _signUp,
          onSignIn: _signIn,
          onVerifyEmail: _verifyEmail,
          onResendCode: TimeMeBackend.resendVerificationCode,
          onRequestReset: TimeMeBackend.requestPasswordReset,
          onResetPassword: _resetPassword,
        ),
      );
      return;
    }
    final nameController = TextEditingController(text: _name);
    final goalController = TextEditingController(text: '$_goalMinutes');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Your TimeMe account'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Signed in as ${user.email}'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Display name'),
            ),
            TextField(
              controller: goalController,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Daily goal (minutes)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              try {
                await TimeMeBackend.removePushTokens(user.id);
              } catch (_) {
                // Signing out must remain possible when the network is down.
              }
              await TimeMeBackend.signOut();
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Sign out'),
          ),
          FilledButton(
            onPressed: () {
              unawaited(_saveProfile(
                nameController.text,
                int.tryParse(goalController.text) ?? _goalMinutes,
              ));
              Navigator.pop(dialogContext);
            },
            child: const Text('Save profile'),
          ),
        ],
      ),
    );
    nameController.dispose();
    goalController.dispose();
  }

  /// Returns false when the server emailed a verification code instead of
  /// signing in.
  Future<bool> _signUp({
    required String displayName,
    required String email,
    required String password,
  }) async {
    final result = await TimeMeBackend.signUp(
      email: email,
      password: password,
      displayName: displayName,
    );
    final user = result.user;
    if (user == null) return false;
    await _activateAccount(user);
    return true;
  }

  Future<void> _signIn(String email, String password) async {
    final user = await TimeMeBackend.signIn(email: email, password: password);
    await _activateAccount(user);
  }

  Future<void> _verifyEmail(String email, String code) async {
    final user = await TimeMeBackend.verifyEmail(email: email, code: code);
    await _activateAccount(user);
  }

  Future<void> _resetPassword(String email, String code, String password) async {
    final user = await TimeMeBackend.resetPassword(
      email: email,
      code: code,
      newPassword: password,
    );
    await _activateAccount(user);
    if (mounted) _notice('Your password was changed. Other devices were signed out.');
  }

  Future<void> _exportAccountData() async {
    try {
      final data = await TimeMeBackend.exportAccountData();
      await Share.share(
        const JsonEncoder.withIndent('  ').convert(data),
        subject: 'TimeMe account data export',
      );
    } catch (error) {
      _notice('Could not export account data: $error');
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your TimeMe account and cloud data. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await TimeMeBackend.deleteAccount();
      final prefs = await SharedPreferences.getInstance();
      for (final key in [
        _tripsKey,
        _settingsKey,
        _profileKey,
        _accountKey,
        _activeKey,
        _selectedModeKey,
      ]) {
        await prefs.remove(key);
      }
      setState(() {
        _trips = [];
        _active = null;
        _settings = const AppSettings();
        _name = '';
        _accountEmail = '';
        _authUserId = null;
        _isSignedUp = false;
        _showWelcome = true;
        _liveMapOnly = false;
        _tab = 0;
      });
      _notice('Your TimeMe account and data were deleted.');
    } catch (error) {
      _notice('Could not delete account: $error');
    }
  }

  /// Decodes a JSON object stored under [key], returning an empty map when the
  /// value is missing or corrupt so one bad value cannot block the rest of
  /// the saved data from loading.
  Map<String, dynamic> _readJsonObject(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Fall through to the log entry below.
    }
    _log?.record(LogType.storage, 'Saved value "$key" was unreadable.');
    return {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _log = await SystemLog.open(prefs);
      _store = TripStore(prefs);
      final loaded = await _store!.load();
      _tripsLoaded = true;
      if (loaded.unreadable) {
        _log?.record(LogType.storage,
            'Trip history was unreadable; restored ${loaded.trips.length} trips from the backup copy.');
        _pendingLoadNotice = loaded.trips.isEmpty
            ? 'Your saved trip history could not be read. It has been kept aside, not deleted.'
            : 'Trip history was damaged; restored ${loaded.trips.length} trips from the backup copy.';
      } else if (loaded.skippedCount > 0) {
        _log?.record(LogType.storage,
            'Skipped ${loaded.skippedCount} unreadable trip records while loading history.');
        _pendingLoadNotice =
            '${loaded.skippedCount} damaged trip record(s) were skipped and kept aside.';
      }
      final rawSettings = _readJsonObject(prefs, _settingsKey);
      final rawProfile = _readJsonObject(prefs, _profileKey);
      _transportModes = List.of(_builtInTransportModes);
      final savedMode = prefs.getString(_selectedModeKey);
      _selectedMode = _normalizeTransportMode(savedMode ?? 'walking');
      _modeSelectionMade = savedMode != null;
      await prefs.setStringList(_transportModesKey, _transportModes);
      if (!_transportModes.contains(_selectedMode)) {
        _selectedMode = _transportModes.first;
      }
      _trips = loaded.trips;
      _settings = AppSettings.fromJson(rawSettings);
      _name = rawProfile['name'] as String? ?? '';
      _goalMinutes = (rawProfile['goalMinutes'] as num?)?.toInt() ?? 30;
      _isSignedUp = false;
      final activeRaw = _readJsonObject(prefs, _activeKey);
      try {
        _active = activeRaw.isEmpty ? null : ActiveTrip.fromJson(activeRaw);
      } catch (error) {
        _active = null;
        _log?.record(LogType.storage, 'Saved active trip was unreadable: $error');
      }
      final user = TimeMeBackend.currentUser;
      if (user != null) await _activateAccount(user);
      if (_settings.autoTracking || _active?.autoTracked == true) {
        _ensureAutoStopTimer();
      }
      await _applyRetention();
      if (_settings.weatherAlerts) {
        _notificationsAllowed = await _notificationsAreEnabled();
        _weatherTimer = Timer.periodic(const Duration(minutes: 15), (_) {
          final point = _current;
          if (point != null) unawaited(_refreshWeather(point));
        });
      }
      if (_settings.autoTracking || _active != null) {
        await _listenForLocations();
      }
      if (_settings.weatherAlerts && _current == null) {
        final permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          unawaited(_locate());
        }
      }
    } catch (error) {
      _notice('Could not load saved TimeMe data: $error');
    } finally {
      if (mounted) {
        setState(() => _loaded = true);
        final loadNotice = _pendingLoadNotice;
        if (loadNotice != null) {
          _pendingLoadNotice = null;
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _notice(loadNotice));
        }
        if (TimeMeBackend.isReady && _authChanges == null) {
          _authChanges = TimeMeBackend.authChanges.listen(_handleSignedOut);
        }
        if (_settings.weatherAlerts && !_notificationsAllowed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _notice(
              'Weather alerts are on, but notifications are disabled.',
              action: SnackBarAction(
                label: 'Settings',
                onPressed: () => unawaited(_openNotificationSettings()),
              ),
            );
          });
        }
      }
    }
  }

  /// Saves trips locally (with backup copy and retries), then syncs to the
  /// cloud in the background so a slow network never delays the local save.
  Future<void> _persistTrips() async {
    if (!_tripsLoaded) {
      // Never overwrite stored history that has not been read yet.
      throw StateError('Trip history has not finished loading.');
    }
    final store = _store ?? TripStore(await SharedPreferences.getInstance());
    _store = store;
    try {
      await store.save(_trips);
    } on StorageFullException {
      _log?.record(LogType.storage, 'Save failed: device storage is full.');
      rethrow;
    } catch (error) {
      _log?.record(LogType.storage, 'Save failed: $error');
      rethrow;
    }
    unawaited(_syncCloud());
  }

  Future<void> _persistActive() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = _active == null
        ? await prefs.remove(_activeKey)
        : await prefs.setString(_activeKey, jsonEncode(_active!.toJson()));
    if (!saved) {
      throw StateError('The active trip could not be saved to this device.');
    }
    await _syncCloud();
  }

  void _notice(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  /// Checks location services and permission before any location access
  /// (SRS 3.2). With [prompt] false nothing is shown or requested, which is
  /// used when silently restarting the GPS stream.
  Future<bool> _ensureLocationPermission(
      {bool background = false, bool prompt = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (prompt) {
        _notice(
          'Location services are off. Turn them on to track trips.',
          action: SnackBarAction(
            label: 'Turn on',
            onPressed: () => unawaited(Geolocator.openLocationSettings()),
          ),
        );
      }
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      if (!prompt) return false;
      // Explain why location is needed before the system dialog appears
      // (SRS 4.2 disclosure; Google Play prominent disclosure).
      if (!await _showLocationDisclosure(background: background)) return false;
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _log?.record(LogType.permission, 'Location permission denied.');
      if (prompt) {
        _notice(
          'Permission Required: allow location access to track trips.',
          action: SnackBarAction(
            label: 'Settings',
            onPressed: () => unawaited(Geolocator.openAppSettings()),
          ),
        );
      }
      return false;
    }
    if (background && permission != LocationPermission.always) {
      if (!prompt) return false;
      if (!await _showLocationDisclosure(background: true)) return false;
      _notice(
        'Permission Required: choose "Allow all the time" for automatic tracking.',
        action: SnackBarAction(
          label: 'Settings',
          onPressed: () => unawaited(Geolocator.openAppSettings()),
        ),
      );
      return false;
    }
    if (prompt && !_settings.locationDisclosureAccepted) {
      await _saveSettings(
          _settings.copyWith(locationDisclosureAccepted: true));
    }
    return true;
  }

  /// In-app disclosure shown before TimeMe asks for location access.
  Future<bool> _showLocationDisclosure({required bool background}) async {
    if (!mounted) return false;
    if (!background && _settings.locationDisclosureAccepted) return true;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => LocationDisclosureDialog(background: background),
    );
    if (accepted == true && !_settings.locationDisclosureAccepted) {
      await _saveSettings(
          _settings.copyWith(locationDisclosureAccepted: true));
    }
    if (accepted != true) {
      _log?.record(LogType.permission, 'User declined the location disclosure.');
    }
    return accepted == true;
  }

  /// GPS update interval (SRS 3.2: poll every 1-5 s while tracking; 5-10 s in
  /// the background).
  Duration get _locationInterval {
    if (_inBackground) return const Duration(seconds: 10);
    return switch (_settings.trackingMode) {
      'accurate' => const Duration(seconds: 2),
      'battery' => const Duration(seconds: 10),
      _ => const Duration(seconds: 5),
    };
  }

  LocationSettings _locationSettings({bool foreground = false}) {
    final accuracy = switch (_settings.trackingMode) {
      'accurate' => LocationAccuracy.bestForNavigation,
      'battery' => LocationAccuracy.low,
      _ => LocationAccuracy.high,
    };
    // No distance filter: updates must keep arriving while standing still so
    // GPS signal loss can be told apart from not moving.
    const distanceFilter = 0;
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        intervalDuration: _locationInterval,
        // One-shot fixes time out; the tracking stream is supervised by the
        // GPS watchdog instead.
        timeLimit: foreground ? null : const Duration(seconds: 30),
        foregroundNotificationConfig: foreground
            ? const ForegroundNotificationConfig(
                notificationTitle: 'TimeMe is tracking',
                notificationText: 'Your trip timer is active.',
                notificationChannelName: 'Trip tracking',
                notificationIcon: AndroidResource(
                    name: 'ic_stat_timeme', defType: 'drawable'),
                enableWakeLock: true,
                setOngoing: true,
                color: Color(0xFF24666B),
              )
            : null,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        timeLimit: foreground ? null : const Duration(seconds: 30),
        activityType: ActivityType.fitness,
        allowBackgroundLocationUpdates: foreground,
        showBackgroundLocationIndicator: foreground,
      );
    }
    return LocationSettings(
      accuracy: accuracy,
      distanceFilter: distanceFilter,
      timeLimit: foreground ? null : const Duration(seconds: 30),
    );
  }

  Future<PointData?> _currentPosition() async {
    final position = await Geolocator.getCurrentPosition(
        locationSettings: _locationSettings());
    if (position.accuracy > 50) {
      throw StateError(
          'GPS accuracy is too low. Move to a clearer location and retry.');
    }
    return PointData(position.latitude, position.longitude);
  }
  Future<void> _listenForLocations() async {
    await _positionSubscription?.cancel();
    if (!await _ensureLocationPermission(background: _settings.autoTracking)) {
      return;
    }
    _ensureMotionSensor();
    _positionSubscription = Geolocator.getPositionStream(
            locationSettings: _locationSettings(foreground: true))
        .listen(
      (position) {
        if (position.latitude < -90 ||
            position.latitude > 90 ||
            position.longitude < -180 ||
            position.longitude > 180 ||
            position.accuracy > 50) {
          return;
        }
        final point = PointData(position.latitude, position.longitude);
        if (mounted) setState(() => _current = point);
        _refreshWeatherAlertLocation(point);
        unawaited(_refreshWeather(point));
        unawaited(_publishOverlayData(point));
        unawaited(_processLocation(point).catchError((Object error) {
          _notice('Could not save trip progress: $error');
        }));
      },
      onError: (Object error) => _notice('Location updates stopped: $error'),
    );
  }

  void _ensureMotionSensor() {
    _motionSubscription ??= userAccelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: 100),
    ).listen(
      (event) {
        _motionSensorAvailable = true;
        final magnitude = math
            .sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
        final now = DateTime.now().millisecondsSinceEpoch;
        if (magnitude >= 1.25) {
          _lastMotionAt = now;
          _motionDetected = true;
        } else if (_lastMotionAt == null || now - _lastMotionAt! > 3000) {
          _motionDetected = false;
        }
      },
      onError: (Object error) {
        _motionSensorAvailable = false;
        _motionDetected = false;
        _notice('Accelerometer unavailable; using GPS movement instead.');
      },
      cancelOnError: false,
    );
    _rotationSubscription ??= gyroscopeEventStream(
      samplingPeriod: const Duration(milliseconds: 100),
    ).listen(
      (event) {
        final magnitude = math
            .sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
        if (magnitude >= 0.5) {
          _lastRotationAt = DateTime.now().millisecondsSinceEpoch;
        }
      },
      onError: (Object error) =>
          _notice('Gyroscope unavailable; using GPS and accelerometer.'),
      cancelOnError: false,
    );
  }

  Future<void> _refreshWeather(PointData point) async {
    if (!_settings.weatherAlerts) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_lastWeatherCheckAt != null &&
        now - _lastWeatherCheckAt! < 15 * 60000) {
      return;
    }
    _lastWeatherCheckAt = now;
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '${point.latitude}',
        'longitude': '${point.longitude}',
        'current': 'temperature_2m,precipitation,weather_code,wind_speed_10m',
        'temperature_unit': 'celsius',
        'wind_speed_unit': 'kmh',
        'timezone': 'auto',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw StateError('Weather service returned ${response.statusCode}.');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final current = data['current'] as Map<String, dynamic>;
      final updated = _WeatherSnapshot(
        code: (current['weather_code'] as num).toInt(),
        temperatureC: (current['temperature_2m'] as num).toDouble(),
        precipitationMm: (current['precipitation'] as num).toDouble(),
        windKmh: (current['wind_speed_10m'] as num).toDouble(),
      );
      final previous = _weather;
      _weather = updated;
      if (mounted) setState(() {});
      await _publishOverlayData(point);
      if (_notificationsAllowed &&
          previous != null &&
          (previous.code != updated.code ||
              (previous.precipitationMm == 0 && updated.precipitationMm > 0) ||
              (previous.precipitationMm > 0 && updated.precipitationMm == 0) ||
              (previous.temperatureC - updated.temperatureC).abs() >= 5 ||
              (previous.windKmh - updated.windKmh).abs() >= 20)) {
        await _showNotification(
          'Weather changed near you',
          '${_weatherDescription(updated.code)}, ${updated.temperatureC.round()} C - ${updated.windKmh.round()} km/h wind',
          id: 1002,
        );
      }
    } catch (error) {
      if (mounted) _notice('Weather update unavailable: $error');
    }
  }

  Future<void> _toggleFloatingMap() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      _notice('The floating map is available on Android.');
      return;
    }
    try {
      if (await FlutterOverlayWindow.isActive()) {
        await FlutterOverlayWindow.closeOverlay();
        _overlayOpen = false;
        _overlayMessages?.cancel();
        return;
      }
      _overlayOpen = false;
      if (_current == null && await _locate() == null) return;
      if (!await FlutterOverlayWindow.isPermissionGranted() &&
          !((await FlutterOverlayWindow.requestPermission()) ?? false)) {
        _notice(
            'Allow TimeMe to display over other apps to use the floating map.');
        return;
      }
      await FlutterOverlayWindow.showOverlay(
        height: 320,
        width: 290,
        alignment: OverlayAlignment.topRight,
        enableDrag: true,
        positionGravity: PositionGravity.auto,
        overlayTitle: 'TimeMe floating map',
        overlayContent: 'Your trip map is open',
      );
      _overlayOpen = true;
      _overlayMessages?.cancel();
      _overlayMessages = FlutterOverlayWindow.overlayListener.listen((event) {
        try {
          final message = jsonDecode(event as String) as Map<String, dynamic>;
          if (message['action'] == 'close') _overlayOpen = false;
        } catch (_) {
          // Ignore position updates sent by the floating window.
        }
      });
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _publishOverlayData(_current);
    } catch (error) {
      _notice('Could not open the floating map: $error');
    }
  }

  Future<void> _publishOverlayData(PointData? point) async {
    if (!_overlayOpen) return;
    try {
      await FlutterOverlayWindow.shareData(jsonEncode({
        'latitude': point?.latitude,
        'longitude': point?.longitude,
        'mode': _active?.mode ?? _selectedMode,
        'startedAt': _active?.startAt,
        'weather': _weather == null
            ? null
            : '${_weatherDescription(_weather!.code)}, ${_weather!.temperatureC.round()}°C',
      }));
    } catch (_) {
      // The overlay can close while a location update is being sent.
    }
  }

  Future<void> _processLocation(PointData point) async {
    if (_busy || _finishingTrip) return;
    final active = _active;
    if (active != null) {
      _active = active.withEnd(point);
      await _persistActive();
      if (active.autoTracked) {
        final previous = _lastAutoPoint;
        final now = DateTime.now().millisecondsSinceEpoch;
        final moved = previous != null && _distance(previous, point) >= 5;
        if (moved) _lastMovementAt = now;
        final rotatedRecently =
            _lastRotationAt != null && now - _lastRotationAt! < 1500;
        final motionRecently =
            _lastMotionAt != null && now - _lastMotionAt! < 3000;
        if (moved || _motionDetected || motionRecently || rotatedRecently) {
          _stationarySince = null;
        } else {
          _stationarySince ??= now;
        }
        _lastAutoPoint = point;
        final stoppedAt = _stationarySince;
        if (stoppedAt != null &&
            DateTime.now().millisecondsSinceEpoch - stoppedAt >=
                _settings.autoStopMinutes * 60000) {
          await _finishTrip(endAt: stoppedAt);
        }
        _lastAutoPointAt = now;
      }
      return;
    }
    if (!_settings.autoTracking) return;
    final previous = _lastAutoPoint;
    final previousAt = _lastAutoPointAt;
    final now = DateTime.now().millisecondsSinceEpoch;
    final staleGap = previousAt != null && now - previousAt > 30000;
    if (staleGap) _resetAutoCandidate();
    _lastAutoPoint = point;
    final distanceMoved =
        previous == null || staleGap ? 0.0 : _distance(previous, point);
    _lastAutoPointAt = now;
    final rotatedRecently =
        _lastRotationAt != null && now - _lastRotationAt! < 1500;
    final motionRecently = _lastMotionAt != null && now - _lastMotionAt! < 3000;
    if (distanceMoved >= 5) {
      _autoCandidateStartPoint ??= previous;
      _autoCandidateStartAt ??= previousAt ?? now;
      _autoCandidateDistance += distanceMoved;
      _lastMovementAt = now;
    } else if (_autoCandidateStartAt != null &&
        now - (_lastMovementAt ?? _autoCandidateStartAt!) > 30000) {
      _resetAutoCandidate();
    }
    if (_autoCandidateStartPoint != null &&
        _autoCandidateDistance >= 45 &&
        (!_motionSensorAvailable ||
            _motionDetected ||
            motionRecently ||
            rotatedRecently ||
            _autoCandidateDistance >= 90)) {
      _active = ActiveTrip(
        id: 'auto-$now',
        startAt: _autoCandidateStartAt ?? now,
        startLocation: _autoCandidateStartPoint,
        endLocation: point,
        mode: _selectedMode,
        autoTracked: true,
      );
      _stationarySince = null;
      _ensureAutoStopTimer();
      _resetAutoCandidate();
      await _persistActive();
      if (mounted) setState(() {});
    }
  }

  void _resetAutoCandidate() {
    _autoCandidateStartPoint = null;
    _autoCandidateStartAt = null;
    _autoCandidateDistance = 0;
  }

  Future<void> _selectTransportMode(String mode) async {
    if (!_builtInTransportModes.contains(mode)) return;
    setState(() {
      _selectedMode = mode;
      _modeSelectionMade = true;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(_selectedModeKey, mode);
      if (!saved) throw StateError('The selected mode could not be saved.');
      await _syncCloud();
    } catch (error) {
      _notice('Could not save transport mode: $error');
    }
  }

  void _ensureAutoStopTimer() {
    _autoStopTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_checkAutomaticStop());
    });
  }

  Future<void> _checkAutomaticStop() async {
    final active = _active;
    if (active == null || !active.autoTracked || _busy || _finishingTrip) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final motionRecently = _lastMotionAt != null && now - _lastMotionAt! < 3000;
    final rotationRecently =
        _lastRotationAt != null && now - _lastRotationAt! < 1500;
    final gpsMovementRecently =
        _lastMovementAt != null && now - _lastMovementAt! < 5000;
    if (_motionDetected ||
        motionRecently ||
        rotationRecently ||
        gpsMovementRecently) {
      _stationarySince = null;
      return;
    }
    _stationarySince ??= now;
    final stopAt = _stationarySince! + _settings.autoStopMinutes * 60000;
    if (now >= stopAt) await _finishTrip(endAt: stopAt);
  }

  double _distance(PointData a, PointData b) => Geolocator.distanceBetween(
      a.latitude, a.longitude, b.latitude, b.longitude);

  Future<void> _startTrip([String mode = 'walking']) async {
    if (_busy || _active != null) return;
    if (!_builtInTransportModes.contains(mode)) mode = 'walking';
    setState(() => _busy = true);
    try {
      if (!await _ensureLocationPermission()) return;
      _notificationsAllowed = await _requestNotificationPermission();
      if (!_notificationsAllowed) {
        _notice('Notifications are off. TimeMe will still track your trip.');
      }
      final point = await _currentPosition();
      _active = ActiveTrip(
        id: '$mode-${DateTime.now().millisecondsSinceEpoch}',
        startAt: DateTime.now().millisecondsSinceEpoch,
        startLocation: point,
        endLocation: point,
        mode: mode,
      );
      _current = point;
      unawaited(_publishOverlayData(point));
      await _persistActive();
      await _listenForLocations();
      if (_notificationsAllowed) {
        unawaited(_showNotification(
            'Trip started', '${_transportModeName(mode)} tracking is on.'));
      }
      if (mounted) setState(() {});
    } catch (error) {
      _notice('Could not start trip: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopTrip() async {
    if (_busy || _active == null) return;
    // The trip ends when Stop is tapped, not when the GPS fix below arrives:
    // freeze the timer now and save this moment as the end time.
    final stopAt = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _busy = true;
      _stoppingAt = stopAt;
    });
    try {
      final active = _active;
      if (active == null) return;
      // Take a fresh fix at stop time so the saved destination reflects where
      // the traveler ended, rather than the last periodic GPS sample. Wait
      // only briefly; otherwise fall back to the last known position.
      PointData? point;
      try {
        point = await _currentPosition().timeout(const Duration(seconds: 5));
      } catch (_) {
        point = _current ?? active.endLocation;
      }
      if (point != null) _current = point;
      _active = (_active ?? active).withEnd(point);
      _lastSavedTrip = null;
      _lastTripWarnings = const [];
      await _finishTrip(endAt: stopAt);
      final saved = _lastSavedTrip;
      if (saved == null) {
        // The trip duplicated one already saved, so nothing new was stored.
        _notice('Tracking Stopped. This trip was already saved.');
        return;
      }
      final travelTime = _duration(saved.durationMs, _settings.units);
      final warnings =
          _lastTripWarnings.isEmpty ? '' : ' ${_lastTripWarnings.join(' ')}';
      _notice('Tracking Stopped. Trip Saved. Travel time: $travelTime.$warnings');
      if (_notificationsAllowed) {
        unawaited(_showNotification('Tracking Stopped',
            'Trip Saved. Travel time: $travelTime.$warnings'));
      }
    } on TripRejectedException catch (error) {
      _notice('Tracking Stopped. $error');
    } catch (error) {
      _notice('Could not save trip: $error');
    } finally {
      _stoppingAt = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordLap() async {
    final active = _active;
    if (active == null || _busy) return;
    final elapsed = DateTime.now().millisecondsSinceEpoch - active.startAt;
    if (elapsed <= 0 ||
        (active.lapCheckpointsMs.isNotEmpty &&
            elapsed <= active.lapCheckpointsMs.last)) {
      return;
    }

    final updated = active.withLap(elapsed);
    setState(() {
      _active = updated;
      _busy = true;
    });

    try {
      await _persistActive();
      _notice(
          'Lap ${updated.lapCheckpointsMs.length}: ${_formatClock(elapsed)}');
    } catch (error) {
      setState(() => _active = active);
      _notice('Could not save lap: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishTrip({int? endAt}) async {
    final active = _active;
    if (active == null || _finishingTrip) return;
    _finishingTrip = true;
    try {
      final wallStop = endAt ?? DateTime.now().millisecondsSinceEpoch;
      // When the device clock was changed mid-trip, correct the end time by
      // the drift measured against monotonic time.
      final clockAdjusted = active.clockAdjusted || _clockGuard.totalDriftMs != 0;
      final stopped =
          _clockGuard.running ? _clockGuard.correctedEnd(wallStop) : wallStop;
      final trip = Trip(
        id: uniqueTripId(active.id, {for (final trip in _trips) trip.id}),
        startAt: active.startAt,
        endAt: stopped,
        durationMs: stopped - active.startAt,
        mode: active.autoTracked ? _classifiedMode(active) : active.mode,
        autoTracked: active.autoTracked,
        startLocation: active.startLocation,
        endLocation: active.endLocation ?? active.startLocation,
        lapCheckpointsMs: active.lapCheckpointsMs,
        lapPoints: active.lapPoints,
        clockAdjusted: clockAdjusted,
        gpsGaps: active.gpsGaps,
        path: _settings.savePath ? active.path : const [],
      );
      final validation = validateTrip(trip);
      if (!validation.isValid) {
        _log?.record(LogType.storage,
            'Trip rejected: ${validation.errors.join(' ')}',
            tripId: trip.id);
        // An invalid record can never become valid, so discard the active
        // trip instead of leaving the user unable to stop it.
        _active = null;
        await _persistActive();
        _clockGuard.stop();
        _stopTrackingIfIdle();
        if (mounted) setState(() {});
        throw TripRejectedException(validation.errors);
      }
      if (isDuplicateTrip(trip, _trips)) {
        _log?.record(LogType.storage, 'Duplicate trip ignored.',
            tripId: trip.id);
        _active = null;
        await _persistActive();
        _clockGuard.stop();
        return;
      }
      for (final warning in validation.warnings) {
        _log?.record(LogType.clock, warning, tripId: trip.id);
      }
      _lastTripWarnings = validation.warnings;
      final previousTrips = List<Trip>.of(_trips);
      // A new list: the loaded history can be unmodifiable (an empty history
      // loads as a const list), so inserting into it would throw.
      _trips = [trip, ..._trips];
      _pruneTrips();
      _active = null;
      try {
        // The store backs up the previous history and retries; if it still
        // fails nothing was written, and the stored active trip is intact.
        await _persistTrips();
      } catch (_) {
        _trips = previousTrips;
        _active = active;
        rethrow;
      }
      try {
        await _persistActive();
      } catch (error) {
        // The trip itself is saved. If the stale active trip is restored on
        // the next launch, the duplicate check discards it.
        _log?.record(LogType.storage,
            'Trip saved, but clearing the active trip failed: $error',
            tripId: trip.id);
      }
      _clockGuard.stop();
      _lastSavedTrip = trip;
      if (!active.autoTracked) {
        _lastAutoPoint = active.endLocation ?? _current;
      }
      if (active.autoTracked) _resetAutoCandidate();
      _stationarySince = null;
      _stopTrackingIfIdle();
      if (mounted) setState(() {});
    } finally {
      _finishingTrip = false;
      // The floating map only hears about the trip on GPS updates, which stop
      // once tracking goes idle; tell it now so its timer stops too.
      unawaited(_publishOverlayData(_current));
    }
  }

  /// Releases GPS and sensor resources when nothing needs them (SRS 2.1.7
  /// shutdown / idle mode).
  void _stopTrackingIfIdle() {
    if (_settings.autoTracking || _active != null) return;
    unawaited(_positionSubscription?.cancel());
    _positionSubscription = null;
    unawaited(_motionSubscription?.cancel());
    _motionSubscription = null;
    unawaited(_rotationSubscription?.cancel());
    _rotationSubscription = null;
    _autoStopTimer?.cancel();
    _autoStopTimer = null;
    _gpsWatchdog?.stop();
  }

  /// Mode for an automatically tracked trip, from the median speed between
  /// path samples (falls back to the selected mode without enough data).
  String _classifiedMode(ActiveTrip active) {
    final speeds = _autoSpeedsKmh;
    if (speeds.length < 3) return active.mode;
    return classifyModeBySpeed(median(speeds));
  }

  Future<void> _toggleAuto(bool enabled) async {
    if (_busy) return;
    if (enabled && !await _ensureLocationPermission(background: true)) return;
    final previous = _settings;
    setState(() {
      _busy = true;
      _settings = _settings.copyWith(autoTracking: enabled);
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_settingsKey, jsonEncode(_settings.toJson()));
      await _syncCloud();
      _lastAutoPoint = null;
      _stationarySince = null;
      if (enabled || _active != null) {
        await _listenForLocations();
      } else {
        await _positionSubscription?.cancel();
        _positionSubscription = null;
        _gpsWatchdog?.stop();
        await _motionSubscription?.cancel();
        _motionSubscription = null;
        await _rotationSubscription?.cancel();
        _rotationSubscription = null;
      }
      if (enabled || _active?.autoTracked == true) {
        _ensureAutoStopTimer();
      } else {
        _autoStopTimer?.cancel();
        _autoStopTimer = null;
      }
      if (!enabled && _active?.autoTracked == true) await _finishTrip();
    } catch (error) {
      _settings = previous;
      _notice('Could not update automatic tracking: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveSettings(AppSettings value) async {
    final old = _settings;
    setState(() => _settings = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_settingsKey, jsonEncode(value.toJson()));
      await _syncCloud();
      if (old.trackingMode != value.trackingMode &&
          (_settings.autoTracking || _active != null)) {
        await _listenForLocations();
      }
      if (old.retentionDays != value.retentionDays) await _applyRetention();
      if (!old.weatherAlerts && value.weatherAlerts) {
        final granted = await _requestNotificationPermission();
        _notificationsAllowed = granted;
        if (!granted) {
          _notice(
            'Enable notifications to receive weather alerts.',
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => unawaited(_openNotificationSettings()),
            ),
          );
        }
        unawaited(_registerPushDevice());
        _weatherTimer?.cancel();
        _weatherTimer = Timer.periodic(const Duration(minutes: 15), (_) {
          final point = _current;
          if (point != null) unawaited(_refreshWeather(point));
        });
        if (_current != null) {
          _refreshWeatherAlertLocation(_current!);
          unawaited(_refreshWeather(_current!));
        } else {
          unawaited(_locate());
        }
      } else if (value.weatherAlerts && _weatherTimer == null) {
        unawaited(_registerPushDevice());
        _weatherTimer = Timer.periodic(const Duration(minutes: 15), (_) {
          final point = _current;
          if (point != null) unawaited(_refreshWeather(point));
        });
      } else if (old.weatherAlerts && !value.weatherAlerts) {
        _weatherTimer?.cancel();
        _weatherTimer = null;
        final userId = _authUserId;
        if (userId != null) {
          unawaited(TimeMeBackend.removePushTokens(userId));
          unawaited(TimeMeBackend.updateWeatherLocation(
            userId: userId,
            latitude: 0,
            longitude: 0,
            enabled: false,
          ));
        }
      }
    } catch (error) {
      _settings = old;
      _notice('Could not save settings: $error');
      if (mounted) setState(() {});
    }
  }

  Future<void> _applyRetention() async {
    final before = _trips.length;
    _pruneTrips();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_retentionRunKey, DateTime.now().millisecondsSinceEpoch);
    if (_trips.length != before) {
      _log?.record(LogType.storage,
          'Retention removed ${before - _trips.length} trips older than ${_settings.retentionDays} days.');
      await _persistTrips();
    }
  }

  /// Runs retention cleanup when it has not run in the last 24 hours
  /// (SRS 3.4: delete expired trips automatically once per day).
  Future<void> _maybeRunDailyRetention() async {
    if (_settings.retentionDays <= 0 || !_tripsLoaded) return;
    final prefs = await SharedPreferences.getInstance();
    final lastRun = prefs.getInt(_retentionRunKey) ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - lastRun <
        Duration.millisecondsPerDay) {
      return;
    }
    try {
      await _applyRetention();
      if (mounted) setState(() {});
    } catch (error) {
      _log?.record(LogType.storage, 'Daily retention cleanup failed: $error');
    }
  }

  /// Keeps trips indefinitely unless the user chose a retention limit.
  void _pruneTrips() {
    _trips = applyRetention(_trips, _settings.retentionDays,
        DateTime.now().millisecondsSinceEpoch);
  }

  Future<PointData?> _locate() async {
    try {
      if (!await _ensureLocationPermission()) return null;
      final point = await _currentPosition();
      if (mounted) setState(() => _current = point);
      if (point != null) {
        _refreshWeatherAlertLocation(point);
        unawaited(_refreshWeather(point));
      }
      return point;
    } catch (error) {
      _notice('Location unavailable: $error');
      return null;
    }
  }

  Future<void> _saveProfile(String name, int goal) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _profileKey,
        jsonEncode({'name': name.trim(), 'goalMinutes': goal.clamp(1, 1440)}),
      );
      final userId = _authUserId;
      if (userId == null) {
        throw StateError('Create an account or sign in to save your profile.');
      }
      _goalMinutes = goal.clamp(1, 1440);
      await TimeMeBackend.saveProfile(
        userId: userId,
        displayName: name.trim(),
        goalMinutes: _goalMinutes,
      );
      setState(() {
        _name = name.trim();
      });
      _notice('Profile saved to your TimeMe account.');
    } catch (error) {
      _notice('Could not save profile: $error');
    }
  }

  void _backToWelcome() {
    setState(() {
      _liveMapOnly = false;
      _showWelcome = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (AppTheme.mode.value != _settings.themeMode) {
      // Settings change in many places; mirror the theme after this frame.
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => AppTheme.mode.value = _settings.themeMode);
    }
    final mapPage = _MapPage(
      trips: _trips,
      active: _active,
      current: _current,
      units: _settings.units,
      selectedMode: _selectedMode,
      modeSelectionMade: _modeSelectionMade,
      weather: _weather,
      transportModes: _transportModes,
      now: _stoppingAt ?? _now,
      busy: _busy,
      onStart: _startTrip,
      onStop: _stopTrip,
      onLap: _recordLap,
      onSelectMode: _selectTransportMode,
      autoTracking: _settings.autoTracking,
      onAutoToggle: _toggleAuto,
      onFloatingMap: _toggleFloatingMap,
      onLocate: _locate,
      onBack: _liveMapOnly ? _backToWelcome : null,
    );
    final analyticsPage = _AnalyticsPage(
      trips: _trips,
      settings: _settings,
      transportModes: _transportModes,
    );
    final settingsPage = _SettingsPage(
      settings: _settings,
      busy: _busy,
      isSignedUp: _isSignedUp,
      name: _name,
      accountEmail: _accountEmail,
      trips: _trips,
      onChange: _saveSettings,
      onAutoToggle: _toggleAuto,
      onAccountTap: _manageAccount,
      onExportAccount: _exportAccountData,
      onDeleteAccount: _deleteAccount,
    );
    final pages = _isSignedUp
        ? [
            _MergedHomeMapPage(map: mapPage, trips: _trips, now: _now),
            analyticsPage,
            settingsPage,
          ]
        : [
            _HomePage(trips: _trips, now: _now),
            mapPage,
            analyticsPage,
            settingsPage,
          ];
    return Scaffold(
      body: _showWelcome
          ? Container(
              width: double.infinity,
              height: double.infinity,
              color: _welcomeBg,
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 760;
                    final left = Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 48 : 24,
                        wide ? 28 : 18,
                        wide ? 48 : 24,
                        wide ? 28 : 18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'A CLOCK FOR EVERY JOURNEY',
                            style: TextStyle(
                              color: _welcomeMuted,
                              fontFamily: AppFonts.logo,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 4,
                            ),
                          ),
                          SizedBox(height: wide ? 38 : 24),
                          Text(
                            'Welcome to',
                            style: TextStyle(
                              color: _welcomeText,
                              fontFamily: AppFonts.display,
                              fontSize: wide ? 30 : 22,
                              height: 0.95,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'TIMEME',
                            style: TextStyle(
                              color: BrandColors.sand,
                              fontFamily: AppFonts.logo,
                              letterSpacing: 2,
                              fontSize: wide ? 112 : 64,
                              height: 1.05,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: wide ? 34 : 20),
                          const Text(
                            "Don't just travel.",
                            style: TextStyle(
                              color: _welcomeMuted,
                              fontFamily: AppFonts.display,
                              fontSize: 26,
                              fontStyle: FontStyle.italic,
                              fontWeight: FontWeight.w600,
                              height: 1.7,
                            ),
                          ),
                          const Spacer(),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              FilledButton(
                                onPressed: () {
                                  setState(() {
                                    _showWelcome = false;
                                    _liveMapOnly = true;
                                    _tab = 0;
                                  });
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: BrandColors.mist,
                                  foregroundColor: BrandColors.tealNight,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 28,
                                    vertical: 18,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                ),
                                child: const Text(
                                  'Continue to Live map',
                                  style: TextStyle(
                                    fontFamily: AppFonts.ui,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () {
                                  setState(() {
                                    _showWelcome = false;
                                    _tab = 3;
                                  });
                                  unawaited(_manageAccount());
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _welcomeText,
                                  side: const BorderSide(
                                    color: _welcomeLine,
                                    width: 2,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 28,
                                    vertical: 18,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                ),
                                child: const Text(
                                  'Sign Up',
                                  style: TextStyle(
                                    fontFamily: AppFonts.ui,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );

                    final now = DateTime.fromMillisecondsSinceEpoch(_now);
                    final clock = Container(
                      margin: EdgeInsets.fromLTRB(
                        wide ? 0 : 24,
                        wide ? 28 : 6,
                        wide ? 28 : 24,
                        wide ? 28 : 18,
                      ),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: _welcomePanel,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _welcomeLine,
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Text(
                                'TIMEME STOPWATCH',
                                style: TextStyle(
                                  color: _welcomeMuted,
                                  fontFamily: AppFonts.logo,
                                  fontSize: wide ? 12 : 10,
                                  letterSpacing: 3,
                                ),
                              ),
                              const Spacer(),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: BrandColors.sand,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'LIVE',
                                style: TextStyle(
                                  color: _welcomeText,
                                  fontFamily: AppFonts.logo,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Expanded(
                            child: CustomPaint(
                              painter: _SplashClockPainter(now),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          const Spacer(),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'LOCAL TIME',
                                style: TextStyle(
                                  color: _welcomeMuted,
                                  fontFamily: AppFonts.logo,
                                  fontSize: 11,
                                  letterSpacing: 3,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                DateFormat('HH:mm:ss').format(now),
                                style: const TextStyle(
                                  color: _welcomeText,
                                  fontFamily: AppFonts.ui,
                                  fontFeatures: AppFonts.tabular,
                                  fontSize: 30,
                                  letterSpacing: 2,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );

                    return wide
                        ? Row(
                            children: [
                              Expanded(child: left),
                              Expanded(child: clock),
                            ],
                          )
                        : Column(
                            children: [
                              // `left` has a Spacer, so it needs a bounded
                              // height: without Expanded, layout fails and
                              // debug builds show a blank screen.
                              Expanded(child: left),
                              SizedBox(
                                height: constraints.maxHeight * 0.42,
                                child: clock,
                              ),
                            ],
                          );
                  },
                ),
              ),
            )
          : _liveMapOnly
              ? (_loaded
                  ? mapPage
                  : Center(
                      child: CircularProgressIndicator(color: _focusGreen),
                    ))
              : DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: _appGradient,
                  ),
                  child: SafeArea(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment(0.72, 0.12),
                                  radius: 1.2,
                                  colors: [_chromeGlow, _chromeGlowClear],
                                  stops: [0, 1],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(painter: _StarfieldPainter()),
                          ),
                        ),
                        if (_loaded)
                          IndexedStack(index: _tab, children: pages)
                        else
                          Center(
                              child: CircularProgressIndicator(
                                  color: _focusGreen)),
                      ],
                    ),
                  ),
                ),
      bottomNavigationBar: _showWelcome || (_liveMapOnly && !_isSignedUp)
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(26, 0, 26, 16),
                child: Container(
                  height: 82,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: _paper.withAlpha(216),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: _line.withValues(alpha: 0.75)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      if (_isSignedUp) ...[
                        _BottomNavItem(
                          label: 'Home',
                          icon: Icons.home_outlined,
                          selected: _tab == 0,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 0;
                          }),
                        ),
                        _BottomNavItem(
                          label: 'Analytics',
                          icon: Icons.query_stats_rounded,
                          selected: _tab == 1,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 1;
                          }),
                        ),
                        _BottomNavItem(
                          label: 'Settings',
                          icon: Icons.settings_rounded,
                          selected: _tab == 2,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 2;
                          }),
                        ),
                      ] else ...[
                        _BottomNavItem(
                          label: 'Home',
                          icon: Icons.home_outlined,
                          selected: _tab == 0,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 0;
                          }),
                        ),
                        _BottomNavItem(
                          label: 'Maps',
                          icon: Icons.map_outlined,
                          selected: _tab == 1,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 1;
                          }),
                        ),
                        _BottomNavItem(
                          label: 'Analytics',
                          icon: Icons.query_stats_rounded,
                          selected: _tab == 2,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 2;
                          }),
                        ),
                        _BottomNavItem(
                          label: 'Settings',
                          icon: Icons.settings_rounded,
                          selected: _tab == 3,
                          onTap: () => setState(() {
                            _liveMapOnly = false;
                            _tab = 3;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? _paper : _focusGreen;
    final background = selected ? _focusGreen : Colors.transparent;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: foreground, size: 22),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: _focusGreen,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashClockPainter extends CustomPainter {
  const _SplashClockPainter(this.now);

  final DateTime now;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * 0.42;

    final facePaint = Paint()
      ..color = BrandColors.tealDeep
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = BrandColors.sand
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, radius, facePaint);
    canvas.drawCircle(center, radius, borderPaint);

    for (var i = 0; i < 60; i++) {
      final angle = (i * math.pi / 30) - math.pi / 2;
      final major = i % 5 == 0;
      final outer = radius * 0.86;
      final inner = radius * (major ? 0.72 : 0.80);
      canvas.drawLine(
        Offset(
          center.dx + math.cos(angle) * inner,
          center.dy + math.sin(angle) * inner,
        ),
        Offset(
          center.dx + math.cos(angle) * outer,
          center.dy + math.sin(angle) * outer,
        ),
        Paint()
          ..color = BrandColors.mist
          ..strokeWidth = major ? 3 : 1,
      );
    }

    void drawHand(double angle, double length, Color color, double width) {
      canvas.drawLine(
        center,
        Offset(
          center.dx + math.cos(angle) * length,
          center.dy + math.sin(angle) * length,
        ),
        Paint()
          ..color = color
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width,
      );
    }

    final seconds = now.second.toDouble();
    final minutes = now.minute.toDouble();
    final hours = now.hour.remainder(12).toDouble();
    drawHand(
      (hours + minutes / 60) * math.pi / 6 - math.pi / 2,
      radius * 0.42,
      BrandColors.mist,
      5,
    );
    drawHand(
      (minutes + seconds / 60) * math.pi / 30 - math.pi / 2,
      radius * 0.58,
      BrandColors.mist,
      3,
    );
    drawHand(
      seconds * math.pi / 30 - math.pi / 2,
      radius * 0.68,
      BrandColors.sand,
      2,
    );
    canvas.drawCircle(
      center,
      5,
      Paint()..color = BrandColors.mist,
    );
  }

  @override
  bool shouldRepaint(covariant _SplashClockPainter oldDelegate) =>
      oldDelegate.now != now;
}

class _MapInputRow extends StatelessWidget {
  const _MapInputRow({
    required this.dotColor,
    required this.hint,
    required this.controller,
    this.onSubmitted,
    this.onTap,
  });

  final Color dotColor;
  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _heroField,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _heroLine),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: controller != null,
                  onSubmitted: onSubmitted,
                  style: TextStyle(
                    color: _onHero,
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: _heroMuted,
                      fontSize: 14,
                    ),
                    border: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _StarfieldPainter extends CustomPainter {
  const _StarfieldPainter();

  static const _stars = <(double, double, double, int)>[
    (0.08, 0.06, 1.1, 150),
    (0.21, 0.10, 1.5, 205),
    (0.47, 0.05, 1.0, 135),
    (0.72, 0.09, 1.4, 195),
    (0.91, 0.16, 1.0, 145),
    (0.13, 0.24, 1.2, 175),
    (0.38, 0.19, 1.0, 140),
    (0.64, 0.25, 1.6, 205),
    (0.84, 0.30, 1.0, 145),
    (0.05, 0.39, 1.5, 195),
    (0.27, 0.35, 1.0, 135),
    (0.52, 0.43, 1.2, 175),
    (0.76, 0.39, 1.0, 145),
    (0.96, 0.47, 1.5, 195),
    (0.17, 0.53, 1.0, 140),
    (0.41, 0.58, 1.4, 190),
    (0.67, 0.54, 1.0, 145),
    (0.88, 0.62, 1.2, 170),
    (0.07, 0.70, 1.0, 135),
    (0.31, 0.73, 1.6, 205),
    (0.57, 0.68, 1.0, 140),
    (0.78, 0.76, 1.3, 180),
    (0.96, 0.81, 1.0, 135),
    (0.18, 0.88, 1.4, 185),
    (0.45, 0.92, 1.0, 140),
    (0.69, 0.89, 1.5, 195),
    (0.87, 0.96, 1.0, 135),
    (0.35, 0.48, 0.8, 120),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (x, y, radius, opacity) in _stars) {
      canvas.drawCircle(
        Offset(size.width * x, size.height * y),
        radius,
        Paint()
          ..color = Color.fromARGB(
            opacity,
            opacity > 180 ? 232 : 255,
            opacity > 180 ? 135 : 248,
            opacity > 180 ? 58 : 232,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StarfieldPainter oldDelegate) => false;
}

String _duration(int milliseconds, [String units = 'seconds']) {
  final seconds = (milliseconds / 1000).round().clamp(0, 1 << 62);
  return switch (units) {
    'seconds' => '$seconds sec',
    'hours' => '${(seconds / 3600).toStringAsFixed(1)} hr',
    _ => '${(seconds / 60).toStringAsFixed(1)} min',
  };
}

String _formatClock(int milliseconds) {
  final seconds = (milliseconds ~/ 1000).clamp(0, 1 << 62);
  final hours = (seconds ~/ 3600).toString().padLeft(2, '0');
  final minutes = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$remainder';
}

String _date(int milliseconds, {bool withTime = false}) =>
    DateFormat(withTime ? 'MMM dd, h:mm a' : 'EEE, MMM d')
        .format(DateTime.fromMillisecondsSinceEpoch(milliseconds));

String _initials(String value) {
  final parts =
      value.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
  final initials = parts.take(2).map((part) => part[0].toUpperCase()).join();
  return initials.isEmpty ? 'T' : initials;
}

String _transportModeName(String mode) => switch (mode) {
      'walking' => 'Walking',
      'cycling' => 'Cycling',
      'okada' => 'Okada',
      'bus' => 'Bus',
      'automatic' => 'Automatic',
      'manual' => 'Manual',
      _ => mode,
    };

IconData _transportModeIcon(String mode) => switch (mode) {
      'walking' => Icons.directions_walk_rounded,
      'cycling' => Icons.directions_bike_rounded,
      'okada' => Icons.two_wheeler_rounded,
      'bus' => Icons.directions_bus_rounded,
      _ => Icons.navigation_rounded,
    };

class _HomePage extends StatelessWidget {
  const _HomePage({required this.trips, required this.now});
  final List<Trip> trips;
  final int now;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: _paper),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
          children: [
            Text(
              'TIMEME',
              style: TextStyle(
                color: _ink,
                fontFamily: AppFonts.logo,
                letterSpacing: 2,
                fontSize: 44,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              "Don't just travel",
              style: TextStyle(
                color: _accent,
                fontFamily: AppFonts.display,
                fontSize: 28,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              height: 170,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _hero,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'LOCAL TIME',
                          style: TextStyle(
                            color: _heroMuted,
                            fontSize: 10,
                            letterSpacing: 2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          DateFormat('HH:mm:ss').format(
                            DateTime.fromMillisecondsSinceEpoch(now),
                          ),
                          style: TextStyle(
                            color: _onHero,
                            fontFamily: AppFonts.ui,
                            fontFeatures: AppFonts.tabular,
                            fontSize: 28,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.schedule_rounded, color: _heroAccent, size: 68),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '${trips.length} completed trips',
              style: TextStyle(
                color: _ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
}

class _MergedHomeMapPage extends StatelessWidget {
  const _MergedHomeMapPage({
    required this.map,
    required this.trips,
    required this.now,
  });
  final Widget map;
  final List<Trip> trips;
  final int now;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: _paper),
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 310,
                child: Stack(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: _hero,
                        borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(28),
                          bottomRight: Radius.circular(28),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 34, 24, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TIMEME',
                            style: TextStyle(
                              color: _onHero,
                              fontFamily: AppFonts.logo,
                              letterSpacing: 2,
                              fontSize: 48,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            "Don't just travel",
                            style: TextStyle(
                              color: _heroAccent,
                              fontFamily: AppFonts.display,
                              fontSize: 28,
                              fontStyle: FontStyle.italic,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Row(
                            children: [
                              Text(
                                '${trips.length}',
                                style: TextStyle(
                                  color: _heroAccent,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'completed trips',
                                style: TextStyle(
                                  color: _heroMuted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: true,
              child: map,
            ),
          ],
        ),
      );
}

class _AnalyticsPage extends StatefulWidget {
  const _AnalyticsPage({
    required this.trips,
    required this.settings,
    required this.transportModes,
  });

  final List<Trip> trips;
  final AppSettings settings;
  final List<String> transportModes;

  @override
  State<_AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<_AnalyticsPage> {
  String _selectedMode = 'all';

  @override
  Widget build(BuildContext context) {
    final modes = ['all', ...widget.transportModes];
    final selectedMode = modes.contains(_selectedMode) ? _selectedMode : 'all';
    final trips = selectedMode == 'all'
        ? widget.trips
        : widget.trips
            .where(
                (trip) => trip.mode.toLowerCase() == selectedMode.toLowerCase())
            .toList();
    final modeTitle = selectedMode == 'all'
        ? 'All transport'
        : _transportModeName(selectedMode);
    final total = trips.fold<int>(0, (sum, trip) => sum + trip.durationMs);
    final average = trips.isEmpty ? 0 : total ~/ trips.length;
    final automatic = trips.where((trip) => trip.autoTracked).length;
    final today = DateTime.now();
    final week = List.generate(7, (index) {
      final date = DateTime(today.year, today.month, today.day - (6 - index));
      final next = date.add(const Duration(days: 1));
      final ms = trips.where((trip) {
        final start = DateTime.fromMillisecondsSinceEpoch(trip.startAt);
        return !start.isBefore(date) && start.isBefore(next);
      }).fold<int>(0, (sum, trip) => sum + trip.durationMs);
      return (date: date, ms: ms);
    });
    final max =
        week.fold<int>(1, (value, day) => day.ms > value ? day.ms : value);
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
      children: [
        _PageHeader(
          eyebrow: 'THE BIG PICTURE',
          title: 'Your movement',
          subtitle: 'A little perspective on your $modeTitle travel.',
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final mode in modes)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _AnalyticsModeTab(
                    label: mode == 'all' ? 'All' : _transportModeName(mode),
                    icon: mode == 'all'
                        ? Icons.all_inclusive_rounded
                        : _transportModeIcon(mode),
                    selected: selectedMode == mode,
                    onTap: () => setState(() => _selectedMode = mode),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _MetricCard(
                label: 'TOTAL TRIPS',
                value: '${trips.length}',
                note: 'All time'),
            _MetricCard(
                label: 'TIME TRACKED',
                value: _duration(total, widget.settings.units),
                note: 'Across every trip'),
            _MetricCard(
                label: 'AVERAGE TRIP',
                value: _duration(average, widget.settings.units),
                note: 'Per completed trip'),
            _MetricCard(
                label: 'AUTO-LOGGED',
                value: '$automatic',
                note: trips.isEmpty
                    ? 'No trips yet'
                    : '${(automatic / trips.length * 100).round()}% of trips'),
          ],
        ),
        const SizedBox(height: 14),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('LAST 7 DAYS',
                  style: TextStyle(
                      color: _muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2)),
              const SizedBox(height: 3),
              Text('Time on the move',
                  style: TextStyle(
                      color: _ink, fontSize: 19, fontWeight: FontWeight.w700)),
              const SizedBox(height: 20),
              SizedBox(
                height: 140,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var index = 0; index < week.length; index++)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: week[index].ms == 0
                                  ? 5
                                  : (week[index].ms / max * 105).clamp(8, 105),
                              width: 22,
                              decoration: BoxDecoration(
                                color: index == 6 ? _accent : _accentSoft,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                                DateFormat('E')
                                    .format(week[index].date)
                                    .substring(0, 1),
                                style: TextStyle(
                                    color: _muted, fontSize: 10)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Divider(color: _line, height: 24),
              Row(
                children: [
                  Icon(Icons.circle, size: 8, color: _accent),
                  const SizedBox(width: 7),
                  Expanded(
                      child: Text('Daily travel time',
                          style: TextStyle(color: _muted, fontSize: 11))),
                  Text(
                    _duration(week.fold<int>(0, (sum, day) => sum + day.ms),
                        widget.settings.units),
                    style: TextStyle(
                        color: _muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Panel(
          child: Row(
            children: [
              Icon(Icons.insights, color: _forest),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trips.isEmpty
                      ? 'Your travel patterns will take shape as you log a few trips.'
                      : 'You’ve logged ${trips.length} ${trips.length == 1 ? 'trip' : 'trips'} so far. Keep tracking to reveal your weekly patterns.',
                  style: TextStyle(color: _ink, height: 1.45),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _SectionHeading(
          eyebrow: '${modeTitle.toUpperCase()} RECORDS',
          title: 'Trip history',
        ),
        if (trips.isEmpty)
          _EmptyState(
            title: selectedMode == 'all'
                ? 'Nothing logged yet'
                : 'No $modeTitle trips yet',
            description: selectedMode == 'all'
                ? 'Your completed trips will show up here.'
                : 'Choose $modeTitle on Home and start a trip to see its analytics here.',
          )
        else
          ...trips.map(
              (trip) => _TripRow(trip: trip, units: widget.settings.units)),
      ],
    );
  }
}

class _AnalyticsModeTab extends StatelessWidget {
  const _AnalyticsModeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? _focusGreen : _panelCream,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? _focusGreen : _line,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: selected ? _white : _focusGreen),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? _white : _focusGreen,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _MapPage extends StatefulWidget {
  const _MapPage({
    required this.trips,
    required this.active,
    required this.current,
    required this.units,
    required this.selectedMode,
    required this.modeSelectionMade,
    required this.weather,
    required this.transportModes,
    required this.now,
    required this.busy,
    required this.onStart,
    required this.onStop,
    required this.onLap,
    required this.onSelectMode,
    required this.autoTracking,
    required this.onAutoToggle,
    required this.onFloatingMap,
    required this.onLocate,
    this.onBack,
  });
  final List<Trip> trips;
  final ActiveTrip? active;
  final PointData? current;
  final String units;
  final String selectedMode;
  final bool modeSelectionMade;
  final _WeatherSnapshot? weather;
  final List<String> transportModes;
  final int now;
  final bool busy;
  final Future<void> Function(String mode) onStart;
  final VoidCallback onStop;
  final VoidCallback onLap;
  final ValueChanged<String> onSelectMode;
  final bool autoTracking;
  final ValueChanged<bool> onAutoToggle;
  final Future<void> Function() onFloatingMap;
  final Future<PointData?> Function() onLocate;
  final VoidCallback? onBack;

  @override
  State<_MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<_MapPage> {
  static const _navigationSpeech = MethodChannel(
    'com.example.timeme/navigation-speech',
  );
  final _mapController = MapController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  List<_MapPlace> _places = [];
  List<_ModeRouteOptions> _modeRoutes = [];
  _MapPlace? _destination;
  String? _focusedRouteMode;
  String? _selectedRouteMode;
  int? _selectedRouteIndex;
  final bool _showCurrentLocation = true;
  final bool _showTripStart = true;
  final bool _showTripEnd = true;
  bool _searching = false;
  bool _searchExpanded = false;
  bool _controlExpanded = true;
  bool _loadingRoutes = false;
  String? _searchError;
  String? _routeError;
  int _searchRequest = 0;
  int _routeRequest = 0;
  int _lastAnnouncedStep = -1;
  bool _voiceMuted = false;

  List<Trip> get trips => widget.trips;
  ActiveTrip? get active => widget.active;
  PointData? get current => widget.current;
  String get units => widget.units;
  String get selectedMode => widget.selectedMode;
  int get now => widget.now;
  bool get busy => widget.busy;
  VoidCallback get onStop => widget.onStop;
  VoidCallback get onLap => widget.onLap;
  Future<PointData?> Function() get onLocate => widget.onLocate;

  _MapRoute? get _activeNavigationRoute {
    final mode = _selectedRouteMode;
    final index = _selectedRouteIndex;
    if (mode == null || index == null) return null;
    for (final options in _modeRoutes) {
      if (options.mode == mode && index < options.routes.length) {
        return options.routes[index];
      }
    }
    return null;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    if (_searchExpanded) {
      _searchFocusNode.unfocus();
      setState(() {
        _searchExpanded = false;
        _searchController.clear();
        _places = [];
        _searchError = null;
      });
      return;
    }
    setState(() => _searchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant _MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final moved = oldWidget.current?.latitude != widget.current?.latitude ||
        oldWidget.current?.longitude != widget.current?.longitude;
    if (oldWidget.active != null && widget.active == null) {
      unawaited(_stopNavigationSpeech());
      _destination = null;
      _modeRoutes = [];
      _focusedRouteMode = null;
      _selectedRouteMode = null;
      _selectedRouteIndex = null;
      _lastAnnouncedStep = -1;
    }
    if (widget.active != null && moved && widget.current != null) {
      _advanceNavigation(widget.current!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _mapController.move(widget.current!.latLng, 16);
      });
    }
  }

  Future<void> _searchPlaces() async {
    _searchFocusNode.unfocus();
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _places = [];
        _searchError = 'Enter a place to search.';
      });
      return;
    }

    final request = ++_searchRequest;
    setState(() {
      _searching = true;
      _places = [];
      _searchError = null;
      _routeError = null;
      _destination = null;
      _modeRoutes = [];
      _focusedRouteMode = null;
      _selectedRouteMode = null;
      _selectedRouteIndex = null;
    });
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'jsonv2',
        'limit': '5',
        'q': query,
      });
      final response = await http.get(uri, headers: const {
        'User-Agent': 'TimeMe/1.0 (OpenStreetMap location search)',
        'Accept-Language': 'en',
      }).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('Place search returned ${response.statusCode}.');
      }
      final data = jsonDecode(response.body) as List<dynamic>;
      final places = data.map((item) {
        final result = item as Map<String, dynamic>;
        final displayName =
            result['display_name'] as String? ?? 'Unknown place';
        final parts = displayName.split(', ');
        return _MapPlace(
          name: parts.first,
          address: parts.skip(1).join(', '),
          point: PointData(
            double.parse(result['lat'] as String),
            double.parse(result['lon'] as String),
          ),
        );
      }).toList();
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _places = places;
        if (places.isEmpty) _searchError = 'No matching places found.';
      });
    } catch (error) {
      if (!mounted || request != _searchRequest) return;
      setState(() => _searchError = 'Could not search places: $error');
    } finally {
      if (mounted && request == _searchRequest) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _locateOnMap() async {
    final point = await onLocate();
    if (point != null && mounted) {
      _mapController.move(point.latLng, 16);
    }
  }

  Future<void> _loadRoutes(_MapPlace place) async {
    final request = ++_routeRequest;
    setState(() {
      _destination = place;
      _places = [];
      _modeRoutes = [];
      _focusedRouteMode = null;
      _selectedRouteMode = null;
      _selectedRouteIndex = null;
      _loadingRoutes = true;
      _routeError = null;
    });
    try {
      final origin = current ?? await onLocate();
      if (origin == null) {
        throw StateError('Allow location access to find routes from here.');
      }
      final modes = widget.transportModes.isEmpty
          ? _builtInTransportModes
          : widget.transportModes;
      final profiles =
          modes.map(_routingProfileFor).whereType<String>().toSet().toList();
      final results = await Future.wait(profiles.map(
        (profile) => _fetchRoutesForProfile(profile, origin, place.point),
      ));
      final resultsByProfile = Map<String, _RouteResult>.fromIterables(
        profiles,
        results,
      );
      final modeRoutes = modes.map((mode) {
        final profile = _routingProfileFor(mode);
        final result = profile == null
            ? const _RouteResult(
                error: 'Route guidance is not available for this mode.',
              )
            : resultsByProfile[profile]!;
        return _ModeRouteOptions(
          mode: mode,
          routes: result.routes,
          error: result.error,
        );
      }).toList();
      if (!mounted || request != _routeRequest) return;
      setState(() {
        _modeRoutes = modeRoutes;
        _focusedRouteMode = modes.contains(selectedMode) &&
                _routingProfileFor(selectedMode) != null
            ? selectedMode
            : modeRoutes
                .firstWhere(
                  (options) => options.routes.isNotEmpty,
                  orElse: () => modeRoutes.first,
                )
                .mode;
      });
      final routePoints = modeRoutes
          .where((options) => options.mode == _focusedRouteMode)
          .expand((options) => options.routes)
          .expand((route) => route.points)
          .toList();
      if (routePoints.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _mapController.fitCamera(
              CameraFit.bounds(
                bounds: LatLngBounds.fromPoints(routePoints),
                padding: const EdgeInsets.all(90),
              ),
            );
          }
        });
      }
    } catch (error) {
      if (!mounted || request != _routeRequest) return;
      setState(() => _routeError = 'Could not load routes: $error');
    } finally {
      if (mounted && request == _routeRequest) {
        setState(() => _loadingRoutes = false);
      }
    }
  }

  Future<_RouteResult> _fetchRoutesForProfile(
    String profile,
    PointData origin,
    PointData destination,
  ) async {
    try {
      final coordinates =
          '${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}';
      final uri = Uri.https(
        'routing.openstreetmap.de',
        '/routed-$profile/route/v1/driving/$coordinates',
        {
          'alternatives': '3',
          'overview': 'full',
          'geometries': 'geojson',
          'steps': 'true',
        },
      );
      final response = await http.get(uri, headers: const {
        'User-Agent': 'TimeMe/1.0 (OpenStreetMap routing)',
      }).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('Route search returned ${response.statusCode}.');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['code'] != 'Ok') {
        return const _RouteResult(error: 'No route is available.');
      }
      final routes = (data['routes'] as List<dynamic>).map((item) {
        final route = item as Map<String, dynamic>;
        final geometry = route['geometry'] as Map<String, dynamic>;
        final coordinates = geometry['coordinates'] as List<dynamic>;
        final legs = route['legs'] as List<dynamic>? ?? const [];
        final steps = <_RouteStep>[];
        for (final legValue in legs) {
          final leg = legValue as Map<String, dynamic>;
          for (final stepValue
              in (leg['steps'] as List<dynamic>? ?? const [])) {
            final step = stepValue as Map<String, dynamic>;
            final maneuver = step['maneuver'] as Map<String, dynamic>?;
            final location = maneuver?['location'] as List<dynamic>?;
            if (location == null || location.length < 2) continue;
            final name = (step['name'] as String? ?? '').trim();
            final type = maneuver?['type'] as String? ?? 'continue';
            final modifier = maneuver?['modifier'] as String?;
            steps.add(_RouteStep(
              instruction: _buildRouteInstruction(type, modifier, name),
              maneuverPoint: LatLng(
                (location[1] as num).toDouble(),
                (location[0] as num).toDouble(),
              ),
              distanceMeters: (step['distance'] as num? ?? 0).toDouble(),
            ));
          }
        }
        return _MapRoute(
          points: coordinates.map((point) {
            final pair = point as List<dynamic>;
            return LatLng(
              (pair[1] as num).toDouble(),
              (pair[0] as num).toDouble(),
            );
          }).toList(),
          distanceMeters: (route['distance'] as num).toDouble(),
          durationSeconds: (route['duration'] as num).toDouble(),
          steps: steps,
        );
      }).toList();
      if (routes.isEmpty) {
        return const _RouteResult(error: 'No route is available.');
      }
      return _RouteResult(routes: routes);
    } catch (error) {
      return _RouteResult(error: 'Could not load routes: $error');
    }
  }

  String? _routingProfileFor(String mode) => switch (mode.toLowerCase()) {
        'walking' => 'foot',
        'cycling' => 'bike',
        'okada' || 'bus' || 'car' || 'driving' => 'car',
        _ => null,
      };

  String _routeModeDescription(String mode) => switch (mode.toLowerCase()) {
        'walking' => 'Walking route',
        'cycling' => 'Cycling route',
        'bus' => 'Road estimate; bus schedules unavailable',
        'car' || 'driving' => 'Driving route',
        _ => 'Mode-specific route guidance unavailable',
      };

  Color _routeColor(String mode) => switch (mode.toLowerCase()) {
        'walking' => _mapTeal,
        'cycling' => _locationBlue,
        'bus' || 'car' || 'driving' => _tripEndRed,
        _ => _muted,
      };

  void _startRoute(String mode, int index) {
    setState(() {
      _focusedRouteMode = mode;
      _selectedRouteMode = mode;
      _selectedRouteIndex = index;
      _lastAnnouncedStep = 0;
      _voiceMuted = false;
    });
    widget.onSelectMode(mode);
    unawaited(widget.onStart(mode));
    final route = _activeNavigationRoute;
    if (route != null && route.steps.isNotEmpty) {
      unawaited(_speakNavigation(route.steps.first.instruction));
    }
  }

  void _advanceNavigation(PointData point) {
    if (widget.active == null) return;
    final route = _activeNavigationRoute;
    if (route == null || _lastAnnouncedStep < 0) return;
    final next = _lastAnnouncedStep + 1;
    if (next >= route.steps.length) return;
    final step = route.steps[next];
    final meters = Geolocator.distanceBetween(
      point.latitude,
      point.longitude,
      step.maneuverPoint.latitude,
      step.maneuverPoint.longitude,
    );
    if (meters <= 140) {
      _lastAnnouncedStep = next;
      final announcement = meters > 30
          ? 'In about ${_routeDistance(meters)}, ${step.instruction}'
          : step.instruction;
      unawaited(_speakNavigation(announcement));
    }
  }

  Future<void> _speakNavigation(String instruction) async {
    if (_voiceMuted) return;
    try {
      await _navigationSpeech.invokeMethod<void>('speak', instruction);
    } on PlatformException {
      // Speech is optional on devices without a working TTS engine.
    } on MissingPluginException {
      // Non-Android builds still retain visual directions.
    }
  }

  Future<void> _toggleNavigationVoice() async {
    setState(() => _voiceMuted = !_voiceMuted);
    if (_voiceMuted) await _stopNavigationSpeech();
  }

  Future<void> _stopNavigationSpeech() async {
    try {
      await _navigationSpeech.invokeMethod<void>('stop');
    } on PlatformException {
      // The speech engine may not be available on this device.
    } on MissingPluginException {
      // Non-Android builds still retain visual directions.
    }
  }

  void _showDirections(_MapRoute route) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _white,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: route.steps.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                        'Step-by-step directions are unavailable for this route.'),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: route.steps.length,
                  itemBuilder: (context, index) => ListTile(
                    leading: CircleAvatar(
                      backgroundColor: _accentSoft,
                      foregroundColor: _ink,
                      child: Text('${index + 1}'),
                    ),
                    title: Text(route.steps[index].instruction),
                    subtitle:
                        Text(_routeDistance(route.steps[index].distanceMeters)),
                  ),
                ),
        ),
      ),
    );
  }

  void _startWithoutRoute() {
    setState(() {
      _selectedRouteMode = null;
      _selectedRouteIndex = null;
      _modeRoutes = [];
      _focusedRouteMode = null;
      _destination = null;
      _routeError = null;
    });
    widget.onSelectMode(selectedMode);
    unawaited(widget.onStart(selectedMode));
  }

  String _routeDuration(double seconds) {
    final minutes = (seconds / 60).ceil();
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    return remainingMinutes == 0
        ? '$hours hr'
        : '$hours hr $remainingMinutes min';
  }

  String _routeDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  bool _markersOverlap(PointData first, PointData second) =>
      Geolocator.distanceBetween(
        first.latitude,
        first.longitude,
        second.latitude,
        second.longitude,
      ) <
      30;

  void _showPointCoordinates(
    BuildContext context,
    String title,
    PointData point,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SelectableText(
          'Latitude: ${point.latitude.toStringAsFixed(6)}\n'
          'Longitude: ${point.longitude.toStringAsFixed(6)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final latest = trips.isEmpty ? null : trips.first;
    final activeRoute = _activeNavigationRoute;
    final visibleModeRoutes = _modeRoutes
        .where((options) =>
            _focusedRouteMode == null || options.mode == _focusedRouteMode)
        .toList();
    final origin = active?.startLocation ??
        (_destination == null ? latest?.startLocation : current);
    final destination =
        _destination?.point ?? (active == null ? latest?.endLocation : null);
    final showStartMarker = _showTripStart &&
        origin != null &&
        (_destination == null || active != null);
    final overlapsStartMarker =
        showStartMarker && current != null && _markersOverlap(origin, current!);
    final showCurrentMarker = _showCurrentLocation &&
        current != null &&
        !overlapsStartMarker &&
        (destination == null || !_markersOverlap(current!, destination));
    final showEndMarker = _showTripEnd && destination != null;
    final center = current?.latLng ??
        destination?.latLng ??
        origin?.latLng ??
        const LatLng(37.7749, -122.4194);
    final points = <LatLng>[
      if (origin != null) origin.latLng,
      if (destination != null && _modeRoutes.isEmpty) destination.latLng,
    ];
    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                if (widget.onBack != null) ...[
                  TextButton.icon(
                    onPressed: widget.onBack,
                    style: TextButton.styleFrom(
                      foregroundColor: _white,
                      backgroundColor: _ink,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text('Go back'),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Card(
                    color: _white,
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: _line,
                      ),
                    ),
                    elevation: 0,
                    child: Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "TimeMe. Don't just travel",
                            style: TextStyle(
                              color: _accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Where are you going?',
                            style: TextStyle(
                              color: _ink,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (defaultTargetPlatform == TargetPlatform.android) ...[
                  const SizedBox(width: 8),
                  FloatingActionButton.small(
                    heroTag: 'floating-map',
                    backgroundColor: _white,
                    foregroundColor: _ink,
                    onPressed: widget.onFloatingMap,
                    tooltip: 'Show floating map over other apps',
                    child: const Icon(Icons.picture_in_picture_alt_rounded),
                  ),
                ],
                const SizedBox(width: 8),
                FloatingActionButton.small(
                  heroTag: 'map-locate',
                  backgroundColor: _white,
                  foregroundColor: _ink,
                  onPressed: _locateOnMap,
                  tooltip: 'Locate me',
                  child: const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(initialCenter: center, initialZoom: 13),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.timeme',
                  ),
                  if (visibleModeRoutes
                      .any((options) => options.routes.isNotEmpty))
                    PolylineLayer(
                      polylines: [
                        for (final options in visibleModeRoutes)
                          for (var index = 0;
                              index < options.routes.length;
                              index++)
                            Polyline(
                              points: options.routes[index].points,
                              strokeWidth: _selectedRouteMode == options.mode &&
                                      _selectedRouteIndex == index
                                  ? 6
                                  : 4,
                              color: _selectedRouteMode == options.mode &&
                                      _selectedRouteIndex == index
                                  ? _locationBlue
                                  : _routeColor(options.mode).withAlpha(135),
                            ),
                      ],
                    )
                  else if (points.length > 1)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                            points: points, strokeWidth: 4, color: _mapTeal),
                      ],
                    ),
                  MarkerLayer(markers: [
                    if (showCurrentMarker)
                      Marker(
                          point: current!.latLng,
                          width: 30,
                          height: 30,
                          child: const Tooltip(
                            message: 'Current location',
                            child: _CurrentLocationMarker(),
                          )),
                    if (showStartMarker)
                      Marker(
                          point: origin.latLng,
                          width: 40,
                          height: 44,
                          alignment: Alignment.bottomCenter,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _showPointCoordinates(
                                context, 'Trip start', origin),
                            child: const Tooltip(
                              message: 'Trip start · tap for coordinates',
                              child: _MapPin(color: _tripStartGreen),
                            ),
                          )),
                    if (showEndMarker)
                      Marker(
                          point: destination.latLng,
                          width: 40,
                          height: 44,
                          alignment: Alignment.bottomCenter,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _showPointCoordinates(
                              context,
                              _destination == null ? 'Trip end' : 'Destination',
                              destination,
                            ),
                            child: Tooltip(
                              message:
                                  '${_destination == null ? 'Trip end' : 'Destination'} · tap for coordinates',
                              child: const _MapPin(color: _tripEndRed),
                            ),
                          )),
                  ]),
                ],
              ),
              if (current == null && origin == null)
                Center(
                  child: Card(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.location_on_outlined,
                              color: _forest, size: 28),
                          SizedBox(height: 8),
                          Text('Your map starts here',
                              style: TextStyle(
                                  color: _ink, fontWeight: FontWeight.w700)),
                          SizedBox(height: 4),
                          Text('Allow location access to see where you are.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: _muted, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 8,
                left: 12,
                right: 12,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.62,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeInOut,
                          width: double.infinity,
                          child: Card(
                            color: _hero,
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(color: _heroLine),
                            ),
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 18, 20, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          "Don’t just travel.",
                                          style: TextStyle(
                                            color: _onHero,
                                            fontFamily: AppFonts.display,
                                            fontSize: 42,
                                            height: 1,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: _controlExpanded
                                            ? 'Hide trip controls'
                                            : 'Show trip controls',
                                        onPressed: () => setState(() =>
                                            _controlExpanded =
                                                !_controlExpanded),
                                        color: _heroMuted,
                                        icon: Icon(_controlExpanded
                                            ? Icons.keyboard_arrow_up
                                            : Icons.tune),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Say where you start and where you are going. TimeMe keeps the time, you keep moving.',
                                    style: TextStyle(
                                      color: _heroMuted,
                                      fontSize: 13,
                                      height: 1.5,
                                    ),
                                  ),
                                  if (_controlExpanded) ...[
                                    const SizedBox(height: 14),
                                    _MapInputRow(
                                      dotColor: _red,
                                      hint: 'From — current location',
                                      controller: null,
                                      onTap: _locateOnMap,
                                    ),
                                    const SizedBox(height: 8),
                                    _MapInputRow(
                                      dotColor: _heroAccent,
                                      hint: 'To — where are you going?',
                                      controller: _searchController,
                                      onSubmitted: (_) => _searchPlaces(),
                                      onTap: _toggleSearch,
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'MODE OF TRANSPORT',
                                      style: TextStyle(
                                        color: _heroMuted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 2,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        for (final mode in const [
                                          'walking',
                                          'cycling',
                                          'car',
                                          'bus'
                                        ])
                                          Expanded(
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                  right: 6),
                                              child: OutlinedButton(
                                                onPressed: () {
                                                  widget.onSelectMode(mode);
                                                  setState(() {});
                                                },
                                                style: OutlinedButton.styleFrom(
                                                  backgroundColor:
                                                      selectedMode == mode
                                                          ? _heroAccent
                                                          : _heroField,
                                                  foregroundColor:
                                                      selectedMode == mode
                                                          ? _onHeroAccent
                                                          : _onHero,
                                                  side: BorderSide(
                                                      color: _heroLine),
                                                  padding: const EdgeInsets
                                                      .symmetric(vertical: 12),
                                                ),
                                                child: Text(
                                                  switch (mode) {
                                                    'walking' => 'Walk',
                                                    'cycling' => 'Bike',
                                                    'car' => 'Car',
                                                    _ => 'Transit',
                                                  },
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: FilledButton.icon(
                                            onPressed: busy
                                                ? null
                                                : _startWithoutRoute,
                                            icon: const Icon(
                                                Icons.play_arrow_rounded),
                                            label: const Text('Start tracking'),
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  _heroAccent,
                                              foregroundColor: _onHeroAccent,
                                              minimumSize: const Size(0, 54),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(30),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        OutlinedButton.icon(
                                          onPressed: () => widget.onAutoToggle(
                                            !widget.autoTracking,
                                          ),
                                          icon: const Icon(
                                              Icons.podcasts_rounded),
                                          label: const Text('Auto track'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                _onHero,
                                            minimumSize: const Size(150, 54),
                                            side: BorderSide(
                                                color: _heroLine),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(30),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (widget.weather != null)
                          Card(
                            color: _white,
                            margin: const EdgeInsets.only(top: 6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              child: Row(
                                children: [
                                  const Icon(Icons.cloud_outlined,
                                      color: _locationBlue, size: 19),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${_weatherDescription(widget.weather!.code)} · ${widget.weather!.temperatureC.round()}°C · ${widget.weather!.windKmh.round()} km/h wind',
                                      style: TextStyle(
                                        color: _ink,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_places.isNotEmpty ||
                            _searchError != null ||
                            _searching) ...[
                          const SizedBox(height: 6),
                          Card(
                            color: _white,
                            margin: EdgeInsets.zero,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 220),
                              child: _searching && _places.isEmpty
                                  ? Padding(
                                      padding: EdgeInsets.all(14),
                                      child: Center(
                                          child: CircularProgressIndicator(
                                              color: _forest)),
                                    )
                                  : _searchError != null && _places.isEmpty
                                      ? Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: Text(_searchError!,
                                              style: TextStyle(
                                                  color: _muted)),
                                        )
                                      : ListView(
                                          shrinkWrap: true,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 4),
                                          children: [
                                            for (final place in _places)
                                              ListTile(
                                                dense: true,
                                                leading: Icon(
                                                    Icons.location_on_outlined,
                                                    color: _forest),
                                                title: Text(place.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis),
                                                subtitle: Text(place.address,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis),
                                                onTap: () => _loadRoutes(place),
                                              ),
                                          ],
                                        ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (active != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Card(
                    color: _white,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.navigation_rounded,
                                  color: _forest),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _destination?.name ?? 'Trip in progress',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: _ink,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      '${_transportModeName(active!.mode)} · ${_formatClock(now - active!.startAt)}',
                                      style: TextStyle(
                                          color: _muted, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.filledTonal(
                                tooltip: 'Record lap',
                                onPressed: busy ? null : onLap,
                                icon: const Icon(Icons.flag_outlined),
                              ),
                              if (active!.lapCheckpointsMs.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Text(
                                      '${active!.lapCheckpointsMs.length}',
                                      style: TextStyle(
                                          color: _muted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700)),
                                ),
                              FilledButton.icon(
                                onPressed: busy ? null : onStop,
                                style: FilledButton.styleFrom(
                                  backgroundColor: _red,
                                  foregroundColor: _onRed,
                                ),
                                icon: const Icon(Icons.stop_circle_outlined),
                                label: Text(busy ? 'SAVING' : 'STOP TRIP'),
                              ),
                            ],
                          ),
                          if (activeRoute != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  Icon(Icons.alt_route,
                                      size: 18, color: _forest),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      activeRoute.steps.isEmpty
                                          ? 'Step-by-step directions unavailable'
                                          : activeRoute
                                              .steps[_lastAnnouncedStep.clamp(
                                              0,
                                              activeRoute.steps.length - 1,
                                            )]
                                              .instruction,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: _ink,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    tooltip: _voiceMuted
                                        ? 'Unmute navigation voice'
                                        : 'Mute navigation voice',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _toggleNavigationVoice,
                                    icon: Icon(_voiceMuted
                                        ? Icons.volume_off
                                        : Icons.volume_up),
                                  ),
                                  IconButton.filledTonal(
                                    tooltip: 'View directions',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        _showDirections(activeRoute),
                                    icon: const Icon(Icons.list_alt),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_modeRoutes.isNotEmpty ||
                  _loadingRoutes ||
                  _routeError != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Card(
                    color: _white,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 300),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                            child: Row(
                              children: [
                                Icon(Icons.alt_route, color: _forest),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _destination?.name ?? 'Routes',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: _ink,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                if (_loadingRoutes)
                                  SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: _forest),
                                  )
                                else
                                  IconButton(
                                    tooltip: 'Clear route results',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => setState(() {
                                      _modeRoutes = [];
                                      _focusedRouteMode = null;
                                      _destination = null;
                                      _routeError = null;
                                      _selectedRouteMode = null;
                                      _selectedRouteIndex = null;
                                    }),
                                    icon: const Icon(Icons.close),
                                  ),
                              ],
                            ),
                          ),
                          if (!_loadingRoutes)
                            Flexible(
                              child: ListView(
                                shrinkWrap: true,
                                padding:
                                    const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                children: [
                                  if (_routeError != null)
                                    Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Text(_routeError!,
                                          style:
                                              TextStyle(color: _muted)),
                                    ),
                                  for (final options in _modeRoutes) ...[
                                    ListTile(
                                      dense: true,
                                      selected:
                                          _focusedRouteMode == options.mode,
                                      selectedTileColor: _accentSoft,
                                      leading: Icon(
                                        _transportModeIcon(options.mode),
                                        color: _routeColor(options.mode),
                                      ),
                                      title: Text(
                                          _transportModeName(options.mode),
                                          style: TextStyle(
                                              color: _ink,
                                              fontWeight: FontWeight.w700)),
                                      subtitle: Text(
                                          _routeModeDescription(options.mode)),
                                      onTap: () => setState(() =>
                                          _focusedRouteMode = options.mode),
                                    ),
                                    if (options.error != null)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            16, 0, 16, 10),
                                        child: Text(options.error!,
                                            style: TextStyle(
                                                color: _muted, fontSize: 12)),
                                      ),
                                    for (var index = 0;
                                        index < options.routes.length;
                                        index++)
                                      ListTile(
                                        dense: true,
                                        selected: _selectedRouteMode ==
                                                options.mode &&
                                            _selectedRouteIndex == index,
                                        selectedTileColor: _accentSoft,
                                        leading: Icon(Icons.alt_route,
                                            color: _forest),
                                        title: Text(
                                            'Route ${String.fromCharCode(65 + index)} · ${_routeDuration(options.routes[index].durationSeconds)}',
                                            style: TextStyle(
                                                color: _ink,
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(_routeDistance(options
                                            .routes[index].distanceMeters)),
                                        trailing: FilledButton(
                                          onPressed: busy || active != null
                                              ? null
                                              : () => _startRoute(
                                                  options.mode, index),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: _forest,
                                            foregroundColor: _white,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12),
                                          ),
                                          child: const Text('START'),
                                        ),
                                      ),
                                    const Divider(height: 1),
                                  ],
                                ],
                              ),
                            ),
                          if (_modeRoutes.any(
                                  (options) => options.routes.isNotEmpty) &&
                              active == null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              child: SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: busy ? null : _startWithoutRoute,
                                  icon: const Icon(Icons.my_location),
                                  label:
                                      const Text('Start trip without a route'),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                Positioned(
                  right: 16,
                  bottom: 20,
                  child: FloatingActionButton.extended(
                    heroTag: 'map-trips',
                    backgroundColor: _ink,
                    foregroundColor: _paper,
                    onPressed: () => _showLoggedTrips(context),
                    icon: const Icon(Icons.history),
                    label: Text('Trips (${trips.length})'),
                  ),
                ),
              ],
              Positioned(
                bottom: 4,
                left: 7,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: _white,
                      borderRadius: BorderRadius.all(Radius.circular(3))),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Text('© OpenStreetMap contributors',
                        style: TextStyle(color: _muted, fontSize: 9)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showLoggedTrips(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.92,
        expand: false,
        builder: (context, scrollController) => Container(
          decoration: BoxDecoration(
            color: _paper,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: ListView.builder(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
            itemCount: trips.isEmpty ? 2 : trips.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: _muted,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      _SectionHeading(
                        eyebrow: 'YOUR LOGBOOK',
                        title: 'Logged trips',
                        action: Text('${trips.length}',
                            style: TextStyle(
                                color: _muted, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                );
              }
              if (trips.isEmpty) {
                return const _EmptyState(
                  title: 'Nothing logged yet',
                  description: 'Your completed trips will show up here.',
                );
              }
              return _TripRow(
                trip: trips[index - 1],
                units: units,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.settings,
    required this.busy,
    required this.isSignedUp,
    required this.name,
    required this.accountEmail,
    required this.trips,
    required this.onChange,
    required this.onAutoToggle,
    required this.onAccountTap,
    required this.onExportAccount,
    required this.onDeleteAccount,
  });

  final AppSettings settings;
  final bool busy;
  final bool isSignedUp;
  final String name;
  final String accountEmail;
  final List<Trip> trips;
  final ValueChanged<AppSettings> onChange;
  final ValueChanged<bool> onAutoToggle;
  final VoidCallback onAccountTap;
  final VoidCallback onExportAccount;
  final VoidCallback onDeleteAccount;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: _paper),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 30),
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Settings',
                      style: TextStyle(
                          color: _ink,
                          fontSize: 32,
                          fontWeight: FontWeight.w800)),
                  SizedBox(height: 5),
                  Text('Choose how TimeMe works for you.',
                      style: TextStyle(color: _muted, fontSize: 14)),
                ],
              ),
            ),
            _PhoneSettingsGroup(
              title: isSignedUp ? 'Account' : 'Sign Up',
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: _accentSoft,
                    child: Icon(
                        isSignedUp
                            ? Icons.check_circle_outline
                            : Icons.person_add_alt_1,
                        color: _forest),
                  ),
                  title: Text(
                      isSignedUp
                          ? (name.isEmpty ? 'TimeMe member' : name)
                          : 'Create your TimeMe account',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(isSignedUp
                      ? accountEmail
                      : 'Create an account or sign in to sync your trips'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onAccountTap,
                ),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Personalization',
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dark mode',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Personalize your TimeMe experience'),
                  value: settings.darkMode,
                  onChanged: (value) =>
                      onChange(settings.copyWith(
                          themeMode: value ? 'dark' : 'light')),
                ),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Tracking',
              children: [
                const Text('Location accuracy',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Text(
                    'Higher accuracy checks your position more often and uses more battery',
                    style: TextStyle(color: _muted, fontSize: 13)),
                _ChoiceRow<String>(
                  values: trackingModes,
                  labels: const ['High accuracy', 'Balanced', 'Battery saver'],
                  value: settings.trackingMode,
                  onChanged: (value) =>
                      onChange(settings.copyWith(trackingMode: value)),
                ),
                const Divider(height: 20),
                const Text('Show travel time in',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                _ChoiceRow<String>(
                  values: durationUnits,
                  labels: const ['Seconds', 'Minutes', 'Hours'],
                  value: settings.units,
                  onChanged: (value) =>
                      onChange(settings.copyWith(units: value)),
                ),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Permissions',
              children: const [
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.my_location_outlined),
                    title: Text('Location'),
                    subtitle: Text('Required for maps and trip tracking'),
                    trailing: Icon(Icons.chevron_right)),
                Divider(height: 1),
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.mic_none_rounded),
                    title: Text('Microphone'),
                    subtitle: Text('Optional voice navigation'),
                    trailing: Icon(Icons.chevron_right)),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Notifications',
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Weather change alerts',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                      'Uses your last location for alerts while the app is closed'),
                  value: settings.weatherAlerts,
                  onChanged: busy
                      ? null
                      : (value) =>
                          onChange(settings.copyWith(weatherAlerts: value)),
                ),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Travel reports',
              children: [
                // Everyone can export, signed in or not: it only reads the
                // trips saved on this device.
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => showTripExportSheet(context,
                        title: 'All trips', trips: trips, units: settings.units),
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Export all trips (text, image or PDF)'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        foregroundColor: _forest),
                  ),
                ),
                for (final period in const ['Daily', 'Weekly', 'Monthly'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.icon(
                      onPressed: () {
                        final now = DateTime.now();
                        final cutoff = period == 'Daily'
                            ? now.subtract(const Duration(days: 1))
                            : period == 'Weekly'
                                ? now.subtract(const Duration(days: 7))
                                : DateTime(now.year, now.month - 1, now.day);
                        final reportTrips = trips
                            .where((trip) =>
                                DateTime.fromMillisecondsSinceEpoch(
                                        trip.startAt)
                                    .isAfter(cutoff))
                            .toList();
                        showTripExportSheet(context,
                            title: '$period report',
                            trips: reportTrips,
                            units: settings.units);
                      },
                      icon: Icon(period == 'Daily'
                          ? Icons.today
                          : period == 'Weekly'
                              ? Icons.view_week
                              : Icons.calendar_month),
                      label: Text('Create $period report'),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          backgroundColor: _forest,
                          foregroundColor: _white),
                    ),
                  ),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Account data',
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.download_outlined),
                  title: const Text('Export my account data'),
                  subtitle: const Text('Download your profile and cloud records'),
                  enabled: isSignedUp,
                  onTap: isSignedUp ? onExportAccount : null,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.delete_forever_outlined, color: _red),
                  title: const Text('Delete my account',
                      style: TextStyle(color: _red)),
                  subtitle: const Text('Permanently remove your account and cloud data'),
                  enabled: isSignedUp,
                  onTap: isSignedUp ? onDeleteAccount : null,
                ),
              ],
            ),
            _PhoneSettingsGroup(
              title: 'Updates',
              children: const [
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.system_update_alt),
                    title: Text('TimeMe is up to date',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('Version 1.0.0')),
              ],
            ),
            // "Rules and policies" and "TimeMe website" groups removed for now:
            // they had no pages or links behind them yet.
          ],
        ),
      );
}

enum _AuthStep { create, signIn, verifyEmail, resetPassword }

/// Sign-up / sign-in dialog. Email verification and password reset use
/// 6-digit codes sent by email and typed in here.
class _AuthenticationDialog extends StatefulWidget {
  const _AuthenticationDialog({
    this.startWithSignIn = false,
    required this.onSignUp,
    required this.onSignIn,
    required this.onVerifyEmail,
    required this.onResendCode,
    required this.onRequestReset,
    required this.onResetPassword,
  });

  /// Returns false when a verification code was emailed instead.
  final Future<bool> Function({
    required String displayName,
    required String email,
    required String password,
  }) onSignUp;
  final Future<void> Function(String email, String password) onSignIn;
  final Future<void> Function(String email, String code) onVerifyEmail;
  final Future<void> Function(String email) onResendCode;
  final Future<void> Function(String email) onRequestReset;
  final Future<void> Function(String email, String code, String password)
      onResetPassword;
  final bool startWithSignIn;

  @override
  State<_AuthenticationDialog> createState() => _AuthenticationDialogState();
}

class _AuthenticationDialogState extends State<_AuthenticationDialog> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  late _AuthStep _step =
      widget.startWithSignIn ? _AuthStep.signIn : _AuthStep.create;
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _emailText => _email.text.trim();

  void _goTo(_AuthStep step, {String? message}) => setState(() {
        _step = step;
        _error = null;
        _message = message;
        _code.clear();
        if (step == _AuthStep.resetPassword) _password.clear();
      });

  /// Runs [action] with the busy spinner; shows its error in the dialog.
  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await action();
    } on BackendException catch (error) {
      if (!mounted) return;
      if (error.code == 'email_not_verified') {
        _goTo(_AuthStep.verifyEmail,
            message: 'Confirm your email first. We sent a new code to $_emailText.');
      } else {
        setState(() => _error = error.message);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _checkCode() {
    final code = _code.text.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 6-digit code from the email.');
      return null;
    }
    return code;
  }

  Future<void> _submit() async {
    switch (_step) {
      case _AuthStep.create:
      case _AuthStep.signIn:
        final creating = _step == _AuthStep.create;
        if (_emailText.isEmpty || _password.text.isEmpty) {
          setState(() => _error = 'Enter your email and password.');
          return;
        }
        if (creating && _name.text.trim().isEmpty) {
          setState(() => _error = 'Enter a display name.');
          return;
        }
        if (creating && _password.text.length < 8) {
          setState(() => _error = 'Use a password with at least 8 characters.');
          return;
        }
        await _run(() async {
          if (creating) {
            final signedIn = await widget.onSignUp(
              displayName: _name.text,
              email: _emailText,
              password: _password.text,
            );
            if (!mounted) return;
            if (signedIn) {
              Navigator.pop(context);
            } else {
              _goTo(_AuthStep.verifyEmail,
                  message: 'We sent a 6-digit code to $_emailText.');
            }
          } else {
            await widget.onSignIn(_emailText, _password.text);
            if (mounted) Navigator.pop(context);
          }
        });
      case _AuthStep.verifyEmail:
        final code = _checkCode();
        if (code == null) return;
        await _run(() async {
          await widget.onVerifyEmail(_emailText, code);
          if (mounted) Navigator.pop(context);
        });
      case _AuthStep.resetPassword:
        final code = _checkCode();
        if (code == null) return;
        if (_password.text.length < 8) {
          setState(() => _error = 'Use a password with at least 8 characters.');
          return;
        }
        await _run(() async {
          await widget.onResetPassword(_emailText, code, _password.text);
          if (mounted) Navigator.pop(context);
        });
    }
  }

  Future<void> _forgotPassword() async {
    if (_emailText.isEmpty) {
      setState(() => _error = 'Enter your email address first.');
      return;
    }
    await _run(() async {
      await widget.onRequestReset(_emailText);
      if (mounted) {
        _goTo(_AuthStep.resetPassword,
            message: 'If $_emailText has an account, we sent it a 6-digit code.');
      }
    });
  }

  Future<void> _resend() => _run(() async {
        if (_step == _AuthStep.resetPassword) {
          await widget.onRequestReset(_emailText);
        } else {
          await widget.onResendCode(_emailText);
        }
        if (mounted) setState(() => _message = 'We sent a new code to $_emailText.');
      });

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final enteringCode =
        step == _AuthStep.verifyEmail || step == _AuthStep.resetPassword;
    final title = switch (step) {
      _AuthStep.create => 'Create your TimeMe account',
      _AuthStep.signIn => 'Sign in',
      _AuthStep.verifyEmail => 'Confirm your email',
      _AuthStep.resetPassword => 'Choose a new password',
    };
    final submitLabel = switch (step) {
      _AuthStep.create => 'Sign up',
      _AuthStep.signIn => 'Sign in',
      _AuthStep.verifyEmail => 'Confirm',
      _AuthStep.resetPassword => 'Save password',
    };
    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (step == _AuthStep.create)
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
            if (!enteringCode)
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email'),
              ),
            if (enteringCode)
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: '6-digit code',
                  counterText: '',
                ),
                onSubmitted: (_) => _submit(),
              ),
            if (step != _AuthStep.verifyEmail)
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: [
                  step == _AuthStep.signIn
                      ? AutofillHints.password
                      : AutofillHints.newPassword,
                ],
                decoration: InputDecoration(
                  labelText:
                      step == _AuthStep.resetPassword ? 'New password' : 'Password',
                  helperText:
                      step == _AuthStep.signIn ? null : 'Use at least 8 characters.',
                ),
                onSubmitted: (_) => _submit(),
              ),
            if (step == _AuthStep.signIn)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _forgotPassword,
                  child: const Text('Forgot password?'),
                ),
              ),
            if (enteringCode)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _resend,
                  child: const Text('Send a new code'),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: const TextStyle(color: _red, fontSize: 12)),
              ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message!,
                    style: TextStyle(color: _forest, fontSize: 12)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () => _goTo(step == _AuthStep.create
                  ? _AuthStep.signIn
                  : step == _AuthStep.signIn
                      ? _AuthStep.create
                      : _AuthStep.signIn),
          child: Text(switch (step) {
            _AuthStep.create => 'I already have an account',
            _AuthStep.signIn => 'Create account',
            _ => 'Back to sign in',
          }),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(submitLabel),
        ),
      ],
    );
  }
}

class _AccountPage extends StatefulWidget {
  const _AccountPage({
    required this.name,
    required this.goal,
    required this.trips,
    required this.onSave,
    required this.onClear,
  });
  final String name;
  final int goal;
  final List<Trip> trips;
  final void Function(String, int) onSave;
  final VoidCallback onClear;

  @override
  State<_AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<_AccountPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _goalController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.name);
    _goalController = TextEditingController(text: '${widget.goal}');
  }

  @override
  void didUpdateWidget(covariant _AccountPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name) _nameController.text = widget.name;
    if (oldWidget.goal != widget.goal) {
      _goalController.text = '${widget.goal}';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _goalController.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    try {
      await Share.share(jsonEncode({
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'trips': widget.trips.map((trip) => trip.toJson()).toList(),
      }));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not export trip history: $error')));
      }
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete trip history?'),
        content: const Text(
            'This removes all saved trips from this device. This can’t be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Delete history',
                  style: TextStyle(color: _forest))),
        ],
      ),
    );
    if (confirmed == true) widget.onClear();
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
        children: [
          const _PageHeader(
            eyebrow: 'ACCOUNT SETTINGS',
            title: 'Account',
            subtitle: 'Manage your profile and on-device trip data.',
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _panelCream,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _line),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 27,
                  backgroundColor: _paper,
                  foregroundColor: _forest,
                  child: Text(_initials(_nameController.text),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _nameController.text.trim().isEmpty
                            ? 'TimeMe user'
                            : _nameController.text.trim(),
                        style: TextStyle(
                            color: _ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text('Personal TimeMe profile',
                          style: TextStyle(color: _muted, fontSize: 12)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: _muted),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SettingsGroup(
            title: 'PERSONAL INFORMATION',
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: _accentSoft,
                    child: Icon(Icons.person_outline, color: _forest, size: 19),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Display name',
                            style: TextStyle(
                                color: _ink, fontWeight: FontWeight.w700)),
                        TextField(
                          controller: _nameController,
                          maxLength: 40,
                          decoration: const InputDecoration(
                            hintText: 'What should we call you?',
                            counterText: '',
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Divider(height: 24, color: _line),
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: _accentSoft,
                    child: Icon(Icons.flag_outlined, color: _forest, size: 19),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Daily travel-time goal',
                            style: TextStyle(
                                color: _ink, fontWeight: FontWeight.w700)),
                        SizedBox(height: 3),
                        Text('Minutes per day',
                            style: TextStyle(color: _muted, fontSize: 11)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 70,
                    child: TextField(
                      controller: _goalController,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      textAlign: TextAlign.end,
                      decoration: const InputDecoration(
                        counterText: '',
                        suffixText: 'min',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => widget.onSave(
                  _nameController.text,
                  int.tryParse(_goalController.text) ?? 30,
                ),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save changes'),
              ),
            ],
          ),
          _SettingsGroup(
            title: 'DATA & PRIVACY',
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: _accentSoft,
                  child:
                      Icon(Icons.download_outlined, color: _forest, size: 19),
                ),
                title: const Text('Export trip history'),
                subtitle: const Text('Save or share a copy of your records'),
                trailing: Icon(Icons.chevron_right, color: _muted),
                onTap: _export,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  radius: 17,
                  backgroundColor: _softRed,
                  child: Icon(Icons.delete_outline, color: _red, size: 19),
                ),
                title: Text('Delete trip history',
                    style: TextStyle(color: _ink)),
                subtitle: const Text('Remove saved trips from this device'),
                trailing: Icon(Icons.chevron_right, color: _muted),
                onTap: _confirmClear,
              ),
            ],
          ),
          _Panel(
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: _forest),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No sign-in required. Your profile and trip data stay on this phone.',
                    style: TextStyle(color: _muted, fontSize: 11, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.values,
    required this.labels,
    required this.value,
    required this.onChanged,
  });
  final List<T> values;
  final List<String> labels;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 11, bottom: 6),
        child: Wrap(
          spacing: 7,
          runSpacing: 7,
          children: List.generate(values.length, (index) {
            final selected = values[index] == value;
            return ChoiceChip(
              label: Text(labels[index]),
              selected: selected,
              onSelected: (_) => onChanged(values[index]),
              selectedColor: _highlight,
              backgroundColor: _paper,
              labelStyle: TextStyle(
                  color: selected ? _ink : _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700),
              side: BorderSide(color: selected ? _accent : _line),
            );
          }),
        ),
      );
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.trip, required this.units});
  final Trip trip;
  final String units;

  @override
  Widget build(BuildContext context) {
    final start = trip.startLocation;
    final end = trip.endLocation;
    final coordinates = start != null && end != null
        ? '${start.latitude.toStringAsFixed(3)}, ${start.longitude.toStringAsFixed(3)}  →  ${end.latitude.toStringAsFixed(3)}, ${end.longitude.toStringAsFixed(3)}'
        : 'Location details unavailable';
    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: _white,
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          CircleAvatar(
              radius: 18,
              backgroundColor: _accentSoft,
              child: Icon(Icons.navigation, color: _forest, size: 17)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_date(trip.startAt, withTime: true),
                    style: TextStyle(
                        color: _ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('$coordinates\nEnded ${_date(trip.endAt, withTime: true)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _muted, fontSize: 9)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_duration(trip.durationMs, units),
                  style: TextStyle(
                      color: _ink, fontSize: 12, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                  '${trip.mode.toUpperCase()}${trip.lapCheckpointsMs.isEmpty ? '' : ' · ${trip.lapCheckpointsMs.length} LAPS'}',
                  style: TextStyle(
                      color: _muted,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8)),
            ],
          ),
          IconButton(
            tooltip: 'Export this trip',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.ios_share, color: _forest, size: 20),
            onPressed: () => showTripExportSheet(context,
                title: 'Trip on ${DateFormat('d MMM').format(DateTime.fromMillisecondsSinceEpoch(trip.startAt))}',
                trips: [trip],
                units: units),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: _white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      );
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
  });
  final String eyebrow;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 21),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(eyebrow,
                style: TextStyle(
                    color: _onChromeMuted,
                    fontFamily: AppFonts.logo,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2)),
            const SizedBox(height: 5),
            Text(title,
                style: TextStyle(
                    fontFamily: AppFonts.display,
                    color: _onChrome, fontSize: 34, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(subtitle,
                style: TextStyle(
                    color: _onChromeMuted, fontSize: 13, height: 1.45)),
          ],
        ),
      );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.eyebrow,
    required this.title,
    this.action,
  });
  final String eyebrow;
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(eyebrow,
                    style: TextStyle(
                        color: _muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1)),
                const SizedBox(height: 3),
                Text(title,
                    style: TextStyle(
                        color: _ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.title, required this.description});
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(
          children: [
            Icon(Icons.explore_outlined, color: _accent, size: 27),
            const SizedBox(height: 10),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: _ink, fontSize: 14, fontWeight: FontWeight.w800)),
            const SizedBox(height: 5),
            Text(description,
                textAlign: TextAlign.center,
                style:
                    TextStyle(color: _muted, fontSize: 11, height: 1.5)),
          ],
        ),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(
      {required this.label, required this.value, required this.note});
  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: (MediaQuery.sizeOf(context).width - 54) / 2,
        child: _Panel(
          child: SizedBox(
            height: 104,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                    radius: 15,
                    backgroundColor: _accentSoft,
                    child: Icon(Icons.insights, color: _forest, size: 16)),
                const SizedBox(height: 9),
                Text(label,
                    maxLines: 1,
                    style: TextStyle(
                        color: _muted,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6)),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: TextStyle(
                          color: _ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w800)),
                ),
                Text(note, style: TextStyle(color: _muted, fontSize: 10)),
              ],
            ),
          ),
        ),
      );
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: _white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    color: _muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1)),
            const SizedBox(height: 13),
            ...children,
          ],
        ),
      );
}

class _PhoneSettingsGroup extends StatelessWidget {
  const _PhoneSettingsGroup({
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: Text(
                title,
                style: TextStyle(
                  color: _muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: _white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _line.withAlpha(150)),
                boxShadow: [
                  BoxShadow(
                    color: _ink.withAlpha(12),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ],
        ),
      );
}

class _CurrentLocationMarker extends StatelessWidget {
  const _CurrentLocationMarker();

  @override
  Widget build(BuildContext context) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: _ink.withAlpha(70), blurRadius: 4),
          ],
        ),
        child: Center(
          child: Container(
            width: 12,
            height: 12,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: _locationBlue,
            ),
          ),
        ),
      );
}

class _MapPin extends StatelessWidget {
  const _MapPin({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.center,
        children: [
          const Icon(Icons.location_on, size: 40, color: Colors.white),
          Icon(Icons.location_on, size: 32, color: color),
        ],
      );
}

String _weatherDescription(int code) => switch (code) {
      0 => 'Clear sky',
      1 => 'Mostly clear',
      2 => 'Partly cloudy',
      3 => 'Overcast',
      45 || 48 => 'Fog',
      51 || 53 || 55 || 56 || 57 => 'Drizzle',
      61 || 63 || 65 || 66 || 67 => 'Rain',
      71 || 73 || 75 || 77 || 85 || 86 => 'Snow',
      80 || 81 || 82 => 'Rain showers',
      95 || 96 || 99 => 'Thunderstorm',
      _ => 'Changing conditions',
    };

class _FloatingMapOverlay extends StatefulWidget {
  const _FloatingMapOverlay();

  @override
  State<_FloatingMapOverlay> createState() => _FloatingMapOverlayState();
}

class _FloatingMapOverlayState extends State<_FloatingMapOverlay> {
  final _mapController = MapController();
  StreamSubscription<dynamic>? _messages;
  PointData? _point;
  String _mode = 'walking';
  String? _weather;
  int? _startedAt;
  int _now = DateTime.now().millisecondsSinceEpoch;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now().millisecondsSinceEpoch);
    });
    _messages = FlutterOverlayWindow.overlayListener.listen((event) {
      try {
        final data = jsonDecode(event as String) as Map<String, dynamic>;
        final lat = data['latitude'] as num?;
        final lon = data['longitude'] as num?;
        final next = lat == null || lon == null
            ? null
            : PointData(lat.toDouble(), lon.toDouble());
        setState(() {
          _point = next;
          _mode = data['mode'] as String? ?? 'walking';
          _startedAt = data['startedAt'] as int?;
          _weather = data['weather'] as String?;
        });
        if (next != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _mapController.move(next.latLng, 15);
          });
        }
      } catch (_) {
        // Ignore messages not containing map state.
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _messages?.cancel();
    super.dispose();
  }

  Future<void> _close() async {
    await FlutterOverlayWindow.shareData(jsonEncode({'action': 'close'}));
    await FlutterOverlayWindow.closeOverlay();
  }

  @override
  Widget build(BuildContext context) {
    final startedAt = _startedAt;
    return Material(
      color: _white,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: _overlayBg,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            child: Row(
              children: [
                Icon(_transportModeIcon(_mode), color: BrandColors.sand, size: 19),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        startedAt == null
                            ? 'TimeMe live map'
                            : '${_transportModeName(_mode)} · ${_formatClock(_now - startedAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _overlayText,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_weather != null)
                        Text(_weather!,
                            style: const TextStyle(
                                color: _overlayMuted, fontSize: 10)),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 30, height: 30),
                  color: _overlayText,
                  tooltip: 'Close floating map',
                  onPressed: _close,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _point?.latLng ?? const LatLng(25.2048, 55.2708),
                initialZoom: 14,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.timeme',
                ),
                if (_point != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _point!.latLng,
                        width: 30,
                        height: 30,
                        child: const _CurrentLocationMarker(),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
