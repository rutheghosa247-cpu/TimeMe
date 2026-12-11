import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TimeMeBackend {
  TimeMeBackend._();

  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _publishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static bool initialized = false;

  static bool get isConfigured => _url.isNotEmpty && _publishableKey.isNotEmpty;

  static Future<void> initialize() async {
    if (!isConfigured) return;
    await Supabase.initialize(url: _url, publishableKey: _publishableKey);
    initialized = true;
  }

  static SupabaseClient get client => Supabase.instance.client;
  static bool get isReady => isConfigured && initialized;
  static User? get currentUser => isReady ? client.auth.currentUser : null;

  static Stream<AuthState> get authChanges => client.auth.onAuthStateChange;

  static Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String displayName,
  }) =>
      client.auth.signUp(
        email: email,
        password: password,
        data: {'display_name': displayName.trim()},
        emailRedirectTo: kIsWeb ? Uri.base.origin : 'timeme://login-callback/',
      );

  static Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) =>
      client.auth.signInWithPassword(email: email, password: password);

  /// Opens the provider's sign-in page. The session arrives later through
  /// [authChanges] once the browser redirects back to the app. The provider
  /// must be enabled in the Supabase dashboard (Authentication > Providers)
  /// and `timeme://login-callback/` added to its redirect URLs.
  static Future<bool> signInWithProvider(OAuthProvider provider) =>
      client.auth.signInWithOAuth(
        provider,
        redirectTo: kIsWeb ? Uri.base.origin : 'timeme://login-callback/',
      );

  static Future<void> signOut() => client.auth.signOut();

  static Future<void> resetPassword(String email) =>
      client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: kIsWeb ? Uri.base.origin : 'timeme://login-callback/',
      );

  static Future<Map<String, dynamic>?> loadProfile(String userId) async {
    final row = await client
        .from('profiles')
        .select('display_name, goal_minutes')
        .eq('user_id', userId)
        .maybeSingle();
    return row;
  }

  static Future<void> saveProfile({
    required String userId,
    required String displayName,
    required int goalMinutes,
  }) async {
    await client.from('profiles').upsert({
      'user_id': userId,
      'display_name': displayName.trim(),
      'goal_minutes': goalMinutes.clamp(1, 1440),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  static Future<Map<String, dynamic>?> loadSnapshot(String userId) async {
    return client
        .from('user_data')
        .select('trips, active_trip, settings, selected_mode')
        .eq('user_id', userId)
        .maybeSingle();
  }

  static Future<void> saveSnapshot({
    required String userId,
    required List<Map<String, dynamic>> trips,
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? activeTrip,
    required String selectedMode,
  }) async {
    await client.from('user_data').upsert({
      'user_id': userId,
      'trips': trips,
      'active_trip': activeTrip,
      'settings': settings,
      'selected_mode': selectedMode,
      'weather_alerts_enabled': settings['weatherAlerts'] == true,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  static Future<void> updateWeatherLocation({
    required String userId,
    required double latitude,
    required double longitude,
    required bool enabled,
  }) async {
    await client.from('user_data').upsert({
      'user_id': userId,
      'weather_alerts_enabled': enabled,
      'current_latitude': enabled ? latitude : null,
      'current_longitude': enabled ? longitude : null,
      'location_updated_at': enabled
          ? DateTime.now().toUtc().toIso8601String()
          : null,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  static Future<void> savePushToken({
    required String userId,
    required String token,
    required String platform,
  }) async {
    await client.from('push_devices').upsert({
      'user_id': userId,
      'token': token,
      'platform': platform,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'token');
  }

  static Future<void> removePushTokens(String userId) async {
    await client.from('push_devices').delete().eq('user_id', userId);
  }

  static Future<Map<String, dynamic>> exportAccountData() async {
    final response = await client.functions.invoke('export-my-data');
    if (response.status < 200 || response.status >= 300) {
      throw StateError('Account export failed (${response.status}).');
    }
    final data = response.data;
    if (data is Map<String, dynamic>) return data;
    throw const FormatException('The account export returned invalid data.');
  }

  static Future<void> deleteAccount() async {
    final response = await client.functions.invoke('delete-my-account');
    if (response.status < 200 || response.status >= 300) {
      throw StateError('Account deletion failed (${response.status}).');
    }
    await client.auth.signOut();
  }
}

@immutable
class FirebaseSetup {
  static bool initialized = false;

  static const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const webVapidKey = String.fromEnvironment('FIREBASE_WEB_VAPID_KEY');

  static String get appId => kIsWeb
      ? webAppId
      : defaultTargetPlatform == TargetPlatform.iOS
          ? iosAppId
          : androidAppId;

  static bool get isConfigured =>
      apiKey.isNotEmpty &&
      projectId.isNotEmpty &&
      senderId.isNotEmpty &&
      appId.isNotEmpty &&
      (!kIsWeb || webVapidKey.isNotEmpty);

  static Future<void> initialize() async {
    if (!isConfigured) return;
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
      ),
    );
    initialized = true;
  }
}
