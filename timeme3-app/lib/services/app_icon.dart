import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the Android launcher icon and launch screen in step with the app's
/// light/dark mode.
///
/// The manifest has two launcher entries (activity-aliases), one with the
/// light icon and one with the dark icon. This tells the native side which
/// one the current theme wants; it switches them when the user leaves the
/// app, and sets the launch-screen colour for the next start (see
/// MainActivity.kt). Other platforms keep their single icon.
class AppIcon {
  AppIcon._();

  static const _channel = MethodChannel('com.example.timeme/app-icon');
  static bool? _sentDark;

  static Future<void> follow({required bool dark}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_sentDark == dark) return;
    _sentDark = dark;
    try {
      await _channel.invokeMethod<void>('setDarkMode', dark);
    } catch (_) {
      // Not fatal: the icon simply stays as it is. Retry on the next change.
      _sentDark = null;
    }
  }
}
