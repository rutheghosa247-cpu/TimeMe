import 'package:flutter/material.dart';

/// Brand typefaces. All are bundled under assets/fonts (SIL OFL licences
/// beside them), so text looks the same offline and on every platform.
///
/// Roles:
/// - [logo]: wordmark and small capital eyebrows. The brand face is
///   Norwester (capitals only); it isn't bundled until its licence is
///   confirmed, so Oswald in capitals stands in.
/// - [display]: headlines and big numbers (Noto Serif Display ExtraCondensed).
/// - [ui]: titles, buttons, tabs and timers (Oswald).
/// - [body]: running text (Noto Serif).
/// Times New Roman MT is for printed/PDF reports only and is not in the app.
class AppFonts {
  AppFonts._();

  static const logo = 'Oswald';
  static const display = 'NotoSerifDisplayExtraCondensed';
  static const ui = 'Oswald';
  static const body = 'NotoSerif';

  /// Digits of equal width, so running timers don't jiggle.
  static const tabular = [FontFeature.tabularFigures()];

  /// Applies the type roles to a Material text theme.
  static TextTheme apply(TextTheme t) => t.copyWith(
        displayLarge: t.displayLarge?.copyWith(fontFamily: display),
        displayMedium: t.displayMedium?.copyWith(fontFamily: display),
        displaySmall: t.displaySmall?.copyWith(fontFamily: display),
        headlineLarge: t.headlineLarge?.copyWith(fontFamily: display),
        headlineMedium: t.headlineMedium?.copyWith(fontFamily: display),
        headlineSmall: t.headlineSmall?.copyWith(fontFamily: display),
        titleLarge: t.titleLarge?.copyWith(fontFamily: ui),
        titleMedium: t.titleMedium?.copyWith(fontFamily: ui),
        titleSmall: t.titleSmall?.copyWith(fontFamily: ui),
        labelLarge: t.labelLarge?.copyWith(fontFamily: ui),
        labelMedium: t.labelMedium?.copyWith(fontFamily: ui),
        labelSmall: t.labelSmall?.copyWith(fontFamily: ui),
        bodyLarge: t.bodyLarge?.copyWith(fontFamily: body),
        bodyMedium: t.bodyMedium?.copyWith(fontFamily: body),
        bodySmall: t.bodySmall?.copyWith(fontFamily: body),
      );
}
