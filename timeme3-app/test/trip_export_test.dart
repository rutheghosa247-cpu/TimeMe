import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeme/models/point_data.dart';
import 'package:timeme/models/trip.dart';
import 'package:timeme/services/trip_export.dart';
import 'package:timeme/theme/app_palette.dart';

/// Set TIMEME_EXPORT_PREVIEW_DIR to a folder to also write the exported
/// text, PNGs and PDF there for a visual check.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final start = DateTime(2026, 12, 10, 8, 5).millisecondsSinceEpoch;
  Trip trip(int i, String mode, int minutes) => Trip(
        id: 'trip-$i',
        startAt: start - i * 86400000,
        endAt: start - i * 86400000 + minutes * 60000,
        durationMs: minutes * 60000,
        mode: mode,
        autoTracked: i.isOdd,
        startLocation: const PointData(6.5244, 3.3792),
        endLocation: PointData(6.5244 + i * 0.01, 3.3792 + 0.02),
        startAddress: i == 0 ? 'Yaba, Lagos' : null,
        endAddress: i == 0 ? 'Victoria Island, Lagos' : null,
        lapCheckpointsMs: const [],
      );
  final trips = [
    trip(0, 'car', 42),
    trip(1, 'okada', 18),
    trip(2, 'walking', 9),
    trip(3, 'bus', 55),
  ];
  final export = TripExport(
      title: 'Weekly report',
      trips: trips,
      units: 'minutes',
      exportedAt: DateTime(2026, 12, 10));
  final previewDir = Platform.environment['TIMEME_EXPORT_PREVIEW_DIR'];

  setUpAll(() async {
    // Tests don't load bundled fonts by themselves.
    for (final (family, files) in [
      ('Oswald', ['Oswald-500.ttf', 'Oswald-600.ttf', 'Oswald-700.ttf']),
      (
        'NotoSerifDisplayExtraCondensed',
        [
          'NotoSerifDisplay-ExtraCondensed-600.ttf',
          'NotoSerifDisplay-ExtraCondensed-600-Italic.ttf'
        ]
      ),
      ('NotoSerif', ['NotoSerif-400.ttf', 'NotoSerif-600.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file'));
      }
      await loader.load();
    }
  });

  test('text lists every trip with totals, newest first', () {
    final text = tripsAsText(export);
    expect(text, startsWith('TIMEME · WEEKLY REPORT'));
    expect(text, contains('Trips: 4'));
    expect(text, contains('From Yaba, Lagos to Victoria Island, Lagos'));
    expect(text.indexOf('1. Thu 10 Dec'), lessThan(text.indexOf('2. Wed 9 Dec')));
    expect(text, contains("Don't Just Travel."));
    if (previewDir != null) File('$previewDir/export.txt').writeAsStringSync(text);
  });

  test('image renders in both palettes', () async {
    for (final (name, palette) in [
      ('light', AppPalette.light),
      ('dark', AppPalette.dark),
    ]) {
      final png = await tripsAsPng(export, palette);
      expect(png.sublist(1, 4), 'PNG'.codeUnits);
      if (previewDir != null) {
        File('$previewDir/export-$name.png').writeAsBytesSync(png);
      }
    }
  });

  test('PDF is a valid document', () async {
    final pdf = await tripsAsPdf(export);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
    if (previewDir != null) File('$previewDir/export.pdf').writeAsBytesSync(pdf);
  });

  test('empty export still works', () async {
    final empty = TripExport(title: 'All trips', trips: const [], units: 'minutes');
    expect(tripsAsText(empty), contains('No trips yet'));
    expect((await tripsAsPdf(empty)).length, greaterThan(1000));
  });
}
