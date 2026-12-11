import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// The signed-in TimeMe account.
@immutable
class BackendUser {
  const BackendUser({required this.id, required this.email});

  final String id;
  final String email;

  factory BackendUser.fromJson(Map<String, dynamic> json) => BackendUser(
        id: json['id'] as String,
        email: json['email'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'email': email};
}

/// Sent on [TimeMeBackend.authChanges] when the session ends: the user signed
/// out, deleted the account, or the session expired and could not be renewed.
@immutable
class BackendSignedOut {
  const BackendSignedOut({this.expired = false});

  /// True when the server rejected the session, not when the user chose to
  /// sign out.
  final bool expired;
}

/// An error from the TimeMe API. [message] is written for users.
class BackendException implements Exception {
  const BackendException(this.message, {this.code = 'error', this.status = 0});

  final String message;

  /// Stable machine-readable code from the API, e.g. `email_not_verified`.
  final String code;
  final int status;

  @override
  String toString() => message;
}

/// Result of [TimeMeBackend.signUp].
@immutable
class SignUpResult {
  const SignUpResult.signedIn(BackendUser this.user) : needsVerification = false;
  const SignUpResult.needsVerification()
      : user = null,
        needsVerification = true;

  final BackendUser? user;

  /// The server emailed a 6-digit code; call [TimeMeBackend.verifyEmail].
  final bool needsVerification;
}

/// Client for the TimeMe API (`TIMEME_API_URL`, e.g.
/// https://api-v1-timeme.itecony.net). Keeps the session in secure storage:
/// the refresh token survives restarts, the short-lived access token is
/// renewed when it runs out.
class TimeMeBackend {
  TimeMeBackend._();

  static const _apiUrl = String.fromEnvironment('TIMEME_API_URL');
  static const _sessionKey = 'timeme.session.v1';
  static const _timeout = Duration(seconds: 20);
  static const _syncTimeout = Duration(seconds: 90);

  static const _storage = FlutterSecureStorage();
  static final _client = http.Client();
  static final _signedOut = StreamController<BackendSignedOut>.broadcast();

  static bool initialized = false;
  static BackendUser? _user;
  static String? _refreshToken;
  static String? _accessToken;
  static DateTime _accessExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  static Future<void>? _refreshing;

  static bool get isConfigured => _apiUrl.isNotEmpty;
  static bool get isReady => isConfigured && initialized;

  /// The signed-in user, restored from storage at start-up (works offline).
  static BackendUser? get currentUser => isReady ? _user : null;

  static Stream<BackendSignedOut> get authChanges => _signedOut.stream;

  static Future<void> initialize() async {
    if (!isConfigured) return;
    try {
      final raw = await _storage.read(key: _sessionKey);
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        _refreshToken = json['refresh_token'] as String?;
        _user = BackendUser.fromJson(
          Map<String, dynamic>.from(json['user'] as Map),
        );
      }
    } catch (error) {
      debugPrint('Stored TimeMe session was unreadable: $error');
      await _storage.delete(key: _sessionKey);
    }
    initialized = true;
  }

  // --- accounts ---

  static Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final json = await _send('POST', '/v1/auth/signup', body: {
      'email': email.trim(),
      'password': password,
      'display_name': displayName.trim(),
    });
    if (json['status'] == 'verification_required') {
      return const SignUpResult.needsVerification();
    }
    return SignUpResult.signedIn(await _startSession(json['session']));
  }

  /// Throws [BackendException] with code `email_not_verified` when the email
  /// still needs its code; the server has then emailed a new one.
  static Future<BackendUser> signIn({
    required String email,
    required String password,
  }) async {
    final json = await _send('POST', '/v1/auth/login',
        body: {'email': email.trim(), 'password': password});
    return _startSession(json['session']);
  }

  static Future<BackendUser> verifyEmail({
    required String email,
    required String code,
  }) async {
    final json = await _send('POST', '/v1/auth/verify-email',
        body: {'email': email.trim(), 'code': code.trim()});
    return _startSession(json['session']);
  }

  static Future<void> resendVerificationCode(String email) =>
      _send('POST', '/v1/auth/resend-code', body: {'email': email.trim()});

  /// Emails a 6-digit code for [resetPassword].
  static Future<void> requestPasswordReset(String email) =>
      _send('POST', '/v1/auth/password/forgot', body: {'email': email.trim()});

  /// Sets a new password with the emailed code, signs out other devices and
  /// signs this one in.
  static Future<BackendUser> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final json = await _send('POST', '/v1/auth/password/reset', body: {
      'email': email.trim(),
      'code': code.trim(),
      'password': newPassword,
    });
    return _startSession(json['session']);
  }

  static Future<void> signOut() async {
    final token = _refreshToken;
    if (token != null) {
      try {
        await _send('POST', '/v1/auth/logout', body: {'refresh_token': token});
      } catch (_) {
        // Signing out must work offline; the server token then just expires.
      }
    }
    await _endSession(expired: false);
  }

  // --- account data (all for the signed-in user) ---

  static Future<Map<String, dynamic>?> loadProfile(String userId) async {
    final json = await _send('GET', '/v1/me/profile', auth: true);
    return _objectOrNull(json['profile']);
  }

  static Future<void> saveProfile({
    required String userId,
    required String displayName,
    required int goalMinutes,
  }) =>
      _send('PUT', '/v1/me/profile', auth: true, body: {
        'display_name': displayName.trim(),
        'goal_minutes': goalMinutes.clamp(1, 1440),
      });

  /// The cloud copy (`trips`, `active_trip`, `settings`, `selected_mode`), or
  /// null when the account has none yet.
  static Future<Map<String, dynamic>?> loadSnapshot(String userId) async {
    final json = await _send('GET', '/v1/me/data', auth: true);
    return _objectOrNull(json['data']);
  }

  static Future<void> saveSnapshot({
    required String userId,
    required List<Map<String, dynamic>> trips,
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? activeTrip,
    required String selectedMode,
  }) =>
      _send(
        'PUT',
        '/v1/me/data',
        auth: true,
        timeout: _syncTimeout,
        body: {
          'trips': trips,
          'settings': settings,
          'active_trip': activeTrip,
          'selected_mode': selectedMode,
        },
      );

  static Future<void> updateWeatherLocation({
    required String userId,
    required double latitude,
    required double longitude,
    required bool enabled,
  }) =>
      _send('PUT', '/v1/me/weather-location', auth: true, body: {
        'enabled': enabled,
        if (enabled) 'latitude': latitude,
        if (enabled) 'longitude': longitude,
      });

  static Future<void> savePushToken({
    required String userId,
    required String token,
    required String platform,
  }) =>
      _send('PUT', '/v1/me/push-devices',
          auth: true, body: {'token': token, 'platform': platform});

  static Future<void> removePushTokens(String userId) =>
      _send('DELETE', '/v1/me/push-devices', auth: true);

  static Future<Map<String, dynamic>> exportAccountData() =>
      _send('GET', '/v1/me/export', auth: true, timeout: _syncTimeout);

  static Future<void> deleteAccount() async {
    await _send('DELETE', '/v1/me', auth: true);
    await _endSession(expired: false);
  }

  // --- session handling ---

  static Future<BackendUser> _startSession(Object? raw) async {
    final session = _objectOrNull(raw);
    if (session == null) {
      throw const BackendException('The server sent an unexpected answer.');
    }
    _accessToken = session['access_token'] as String;
    _refreshToken = session['refresh_token'] as String;
    final ttl = (session['expires_in'] as num?)?.toInt() ?? 900;
    _accessExpiresAt = DateTime.now().add(Duration(seconds: ttl));
    _user = BackendUser.fromJson(
      Map<String, dynamic>.from(session['user'] as Map),
    );
    await _storage.write(
      key: _sessionKey,
      value: jsonEncode({'refresh_token': _refreshToken, 'user': _user!.toJson()}),
    );
    return _user!;
  }

  static Future<void> _endSession({required bool expired}) async {
    final hadUser = _user != null;
    _user = null;
    _accessToken = null;
    _refreshToken = null;
    _accessExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);
    await _storage.delete(key: _sessionKey);
    if (hadUser) _signedOut.add(BackendSignedOut(expired: expired));
  }

  /// Swaps the refresh token for a new pair; one refresh at a time.
  static Future<void> _refresh() => _refreshing ??= () async {
        try {
          final token = _refreshToken;
          if (token == null) {
            throw const BackendException('Sign in required.',
                code: 'unauthorized', status: 401);
          }
          try {
            final json = await _send('POST', '/v1/auth/refresh',
                body: {'refresh_token': token});
            await _startSession(json['session']);
          } on BackendException catch (error) {
            if (error.status == 401) await _endSession(expired: true);
            rethrow;
          }
        } finally {
          _refreshing = null;
        }
      }();

  static Future<String> _validAccessToken() async {
    final soon = DateTime.now().add(const Duration(seconds: 30));
    if (_accessToken == null || _accessExpiresAt.isBefore(soon)) {
      await _refresh();
    }
    return _accessToken!;
  }

  static Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = false,
    Duration timeout = _timeout,
    bool retried = false,
  }) async {
    if (!isConfigured) {
      throw const BackendException('Accounts are not set up in this build.');
    }
    final headers = <String, String>{
      if (body != null) 'Content-Type': 'application/json',
      if (auth) 'Authorization': 'Bearer ${await _validAccessToken()}',
    };
    final request = http.Request(method, Uri.parse('$_apiUrl$path'))
      ..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);

    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const BackendException(
          'TimeMe took too long to answer. Check your connection and try again.',
          code: 'timeout');
    } catch (_) {
      throw const BackendException(
          'Could not reach TimeMe. Check your internet connection.',
          code: 'network');
    }

    Map<String, dynamic> json = const {};
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) json = Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Non-JSON error page from a proxy; handled below by status.
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return json;

    // Access token rejected (e.g. server restarted with a new secret): renew
    // once and retry.
    if (auth && response.statusCode == 401 && !retried) {
      _accessToken = null;
      return _send(method, path,
          body: body, auth: auth, timeout: timeout, retried: true);
    }
    throw BackendException(
      json['message'] as String? ??
          'TimeMe could not complete the request (${response.statusCode}).',
      code: json['error'] as String? ?? 'http_${response.statusCode}',
      status: response.statusCode,
    );
  }

  static Map<String, dynamic>? _objectOrNull(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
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
