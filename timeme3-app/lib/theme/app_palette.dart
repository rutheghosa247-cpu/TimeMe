import 'package:flutter/widgets.dart';

/// The Teal & Sand brand: Harbour Teal #24666B, Mist #E5E1E1, Sand #E0D4A9.
///
/// Light mode: Teal leads (buttons, hero cards), Sand highlights.
/// Dark mode: they swap, because Teal is too dark to stand out on a dark
/// ground: Sand leads and Teal highlights.
///
/// Every text pair here passes WCAG AA (4.5:1), except Sand on Teal and Teal
/// on Sand (4.4:1): use those only for large text (18 pt+, or 14 pt bold) and
/// icons.
class BrandColors {
  BrandColors._();

  static const teal = Color(0xFF24666B);
  static const tealDeep = Color(0xFF1B4F53);
  static const tealNight = Color(0xFF0E2426);
  static const mist = Color(0xFFE5E1E1);
  static const sand = Color(0xFFE0D4A9);
  static const white = Color(0xFFFFFFFF);
}

/// Colours that change between light and dark mode.
class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.page,
    required this.card,
    required this.panel,
    required this.text,
    required this.textSoft,
    required this.muted,
    required this.line,
    required this.chromeTop,
    required this.chromeMid,
    required this.chromeGlow,
    required this.onChrome,
    required this.onChromeMuted,
    required this.hero,
    required this.onHero,
    required this.heroMuted,
    required this.heroAccent,
    required this.heroLine,
    required this.accent,
    required this.onAccent,
    required this.highlight,
    required this.faster,
    required this.incident,
  });

  final Brightness brightness;

  /// Page background.
  final Color page;

  /// Cards, panels, sheets.
  final Color card;

  /// Secondary panels and unselected chips.
  final Color panel;

  /// Primary text and icons on [page]/[card].
  final Color text;

  /// Secondary icon/accent colour on [page]/[card].
  final Color textSoft;

  final Color muted;
  final Color line;

  /// The app background behind every page (status bar, page headers).
  final Color chromeTop;
  final Color chromeMid;

  /// Soft glow painted over the top-right of [chromeTop].
  final Color chromeGlow;
  final Color onChrome;
  final Color onChromeMuted;

  /// Hero cards (home clock card, live trip card).
  final Color hero;
  final Color onHero;
  final Color heroMuted;

  /// Numbers and icons on [hero]: large text only.
  final Color heroAccent;
  final Color heroLine;

  /// Buttons, selected states, links and active icons on [page]/[card].
  final Color accent;
  final Color onAccent;

  /// Selected chips and tinted containers. Text on it uses [text].
  final Color highlight;

  /// Condition signals as text on [page]/[card].
  final Color faster;
  final Color incident;

  bool get isDark => brightness == Brightness.dark;

  /// [accent] at 20% for tinted backgrounds.
  Color get accentSoft => accent.withAlpha(0x33);

  static const light = AppPalette(
    brightness: Brightness.light,
    page: BrandColors.mist,
    card: Color(0xFFF4F2F1),
    panel: Color(0xFFECE9E8),
    text: Color(0xFF13292B),
    textSoft: BrandColors.teal,
    muted: Color(0xFF4E6365),
    line: Color(0xFFC9C3BF),
    chromeTop: BrandColors.mist,
    chromeMid: Color(0xFFEDEAE6),
    chromeGlow: Color(0x99E0D4A9),
    onChrome: Color(0xFF13292B),
    onChromeMuted: Color(0xFF4E6365),
    hero: BrandColors.teal,
    onHero: BrandColors.white,
    heroMuted: Color(0xFFDCE7E6),
    heroAccent: BrandColors.sand,
    heroLine: Color(0xFF3B7C81),
    accent: BrandColors.teal,
    onAccent: BrandColors.white,
    highlight: BrandColors.sand,
    faster: Color(0xFF2E7D1E),
    incident: Color(0xFFB23A2A),
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    page: BrandColors.tealNight,
    card: Color(0xFF163538),
    panel: Color(0xFF1C3F42),
    text: BrandColors.mist,
    textSoft: BrandColors.sand,
    muted: Color(0xFF9DB3B4),
    line: Color(0xFF2A4F52),
    chromeTop: BrandColors.tealNight,
    chromeMid: Color(0xFF12302F),
    chromeGlow: Color(0x3324666B),
    onChrome: BrandColors.mist,
    onChromeMuted: Color(0xFF9DB3B4),
    hero: BrandColors.sand,
    onHero: BrandColors.tealNight,
    heroMuted: Color(0xFF3F5557),
    heroAccent: BrandColors.teal,
    heroLine: Color(0xFFCFC198),
    accent: BrandColors.sand,
    onAccent: BrandColors.tealNight,
    highlight: BrandColors.teal,
    faster: Color(0xFF7CCB5E),
    incident: Color(0xFFF08070),
  );
}

/// The app-wide theme mode ('system', 'light' or 'dark'), mirrored from
/// [AppSettings.themeMode]. The root widget listens to it and rebuilds.
class AppTheme {
  AppTheme._();

  static final mode = ValueNotifier<String>('light');
  static AppPalette _current = AppPalette.light;

  static AppPalette get palette => _current;

  /// Recomputes [palette] from [mode] and the platform brightness.
  /// Returns true when the palette changed.
  static bool resolve(Brightness platformBrightness) {
    final dark = mode.value == 'dark' ||
        (mode.value == 'system' && platformBrightness == Brightness.dark);
    final next = dark ? AppPalette.dark : AppPalette.light;
    if (identical(next, _current)) return false;
    _current = next;
    return true;
  }
}
