/// Allowed values (SRS 3.4: settings must be one of the allowed values).
const trackingModes = ['accurate', 'balanced', 'battery'];
const durationUnits = ['seconds', 'minutes', 'hours'];
const themeModes = ['system', 'light', 'dark'];
const retentionChoices = [0, 7, 30, 90, 365];
const autoStopChoices = [2, 5, 10, 15];

class AppSettings {
  const AppSettings({
    this.autoTracking = false,
    this.autoStopMinutes = 5,
    this.autoStopManual = false,
    this.units = 'minutes',
    this.retentionDays = 0,
    this.trackingMode = 'balanced',
    this.weatherAlerts = false,
    this.themeMode = 'light',
    this.savePath = false,
    this.locationDisclosureAccepted = false,
    this.cloudSyncConsent,
  });

  final bool autoTracking;
  final int autoStopMinutes;

  /// Also auto-stop manually started trips after [autoStopMinutes] without
  /// movement. Off by default so waiting at a bus stop doesn't end a trip.
  final bool autoStopManual;
  final String units;

  /// 0 keeps trips forever.
  final int retentionDays;
  final String trackingMode;
  final bool weatherAlerts;
  final String themeMode;

  /// Store a sampled route path with each trip.
  final bool savePath;
  final bool locationDisclosureAccepted;

  /// null until the user has been asked; false means trips stay on-device.
  final bool? cloudSyncConsent;

  bool get darkMode => themeMode == 'dark';

  AppSettings copyWith({
    bool? autoTracking,
    int? autoStopMinutes,
    bool? autoStopManual,
    String? units,
    int? retentionDays,
    String? trackingMode,
    bool? weatherAlerts,
    String? themeMode,
    bool? savePath,
    bool? locationDisclosureAccepted,
    bool? cloudSyncConsent,
  }) =>
      AppSettings(
        autoTracking: autoTracking ?? this.autoTracking,
        autoStopMinutes: autoStopMinutes ?? this.autoStopMinutes,
        autoStopManual: autoStopManual ?? this.autoStopManual,
        units: units ?? this.units,
        retentionDays: retentionDays ?? this.retentionDays,
        trackingMode: trackingMode ?? this.trackingMode,
        weatherAlerts: weatherAlerts ?? this.weatherAlerts,
        themeMode: themeMode ?? this.themeMode,
        savePath: savePath ?? this.savePath,
        locationDisclosureAccepted:
            locationDisclosureAccepted ?? this.locationDisclosureAccepted,
        cloudSyncConsent: cloudSyncConsent ?? this.cloudSyncConsent,
      );

  Map<String, dynamic> toJson() => {
        'autoTrackingEnabled': autoTracking,
        'autoStopMinutes': autoStopMinutes,
        'autoStopManual': autoStopManual,
        'units': units,
        'retentionDays': retentionDays,
        'trackingMode': trackingMode,
        'weatherAlerts': weatherAlerts,
        'themeMode': themeMode,
        // Kept for older app versions that only know the boolean.
        'darkMode': darkMode,
        'savePath': savePath,
        'locationDisclosureAccepted': locationDisclosureAccepted,
        if (cloudSyncConsent != null) 'cloudSyncConsent': cloudSyncConsent,
      };

  /// Unknown or out-of-range values fall back to the defaults instead of
  /// being accepted.
  factory AppSettings.fromJson(Map<String, dynamic> json) {
    const defaults = AppSettings();
    final legacyDark = json['darkMode'] == true;
    return AppSettings(
      autoTracking: _bool(json['autoTrackingEnabled'], defaults.autoTracking),
      autoStopMinutes: _intInRange(
          json['autoStopMinutes'], 1, 60, defaults.autoStopMinutes),
      autoStopManual: _bool(json['autoStopManual'], defaults.autoStopManual),
      units: _oneOf(json['units'], durationUnits, defaults.units),
      retentionDays:
          _intInRange(json['retentionDays'], 0, 3650, defaults.retentionDays),
      trackingMode:
          _oneOf(json['trackingMode'], trackingModes, defaults.trackingMode),
      weatherAlerts: _bool(json['weatherAlerts'], defaults.weatherAlerts),
      themeMode: _oneOf(json['themeMode'], themeModes,
          legacyDark ? 'dark' : defaults.themeMode),
      savePath: _bool(json['savePath'], defaults.savePath),
      locationDisclosureAccepted: _bool(
          json['locationDisclosureAccepted'],
          defaults.locationDisclosureAccepted),
      cloudSyncConsent: json['cloudSyncConsent'] is bool
          ? json['cloudSyncConsent'] as bool
          : null,
    );
  }
}

bool _bool(Object? value, bool fallback) => value is bool ? value : fallback;

int _intInRange(Object? value, int min, int max, int fallback) {
  if (value is! num || !value.isFinite) return fallback;
  final number = value.toInt();
  return number < min || number > max ? fallback : number;
}

String _oneOf(Object? value, List<String> allowed, String fallback) =>
    value is String && allowed.contains(value) ? value : fallback;
