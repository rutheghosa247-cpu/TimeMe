import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/trip.dart';
import '../theme/app_fonts.dart';
import '../theme/app_palette.dart';
import 'movement.dart';
import 'reports.dart';

/// What to export: a titled set of trips (one trip, a report period, or the
/// whole history). Exports work with or without an account: they only read
/// the trips on this device.
class TripExport {
  TripExport({
    required this.title,
    required List<Trip> trips,
    required this.units,
    DateTime? exportedAt,
  })  : trips = List.of(trips)..sort((a, b) => b.startAt.compareTo(a.startAt)),
        exportedAt = exportedAt ?? DateTime.now();

  final String title;

  /// Newest first.
  final List<Trip> trips;

  /// Duration unit from settings: seconds, minutes or hours.
  final String units;
  final DateTime exportedAt;

  int get totalMs => trips.fold(0, (sum, trip) => sum + trip.durationMs);
  int get averageMs => trips.isEmpty ? 0 : totalMs ~/ trips.length;
  double get distanceKm =>
      trips.fold(0.0, (sum, t) => sum + (tripDistanceMeters(t) ?? 0)) / 1000;

  String get dateRange {
    if (trips.isEmpty) return 'No trips yet';
    final first = _date(trips.last.startAt);
    final last = _date(trips.first.startAt);
    return first == last ? first : '$first – $last';
  }

  String get fileStem {
    final slug = title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    return 'TimeMe-$slug-${DateFormat('yyyy-MM-dd').format(exportedAt)}';
  }
}

const _tagline = "Don't Just Travel.";

String modeLabel(String mode) => switch (mode) {
      'walking' => 'Walking',
      'cycling' => 'Cycling',
      'car' => 'Car',
      'okada' => 'Okada',
      'bus' => 'Bus',
      _ => mode.isEmpty ? 'Trip' : mode[0].toUpperCase() + mode.substring(1),
    };

String _date(int ms) =>
    DateFormat('d MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(ms));
String _day(int ms) =>
    DateFormat('EEE d MMM').format(DateTime.fromMillisecondsSinceEpoch(ms));
String _time(int ms) =>
    DateFormat('HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ms));

String _place(String? address, double? lat, double? lon) {
  if (address != null && address.trim().isNotEmpty) return address.trim();
  if (lat == null || lon == null) return 'Unknown place';
  return '${lat.toStringAsFixed(3)}, ${lon.toStringAsFixed(3)}';
}

String _from(Trip t) => _place(
    t.startAddress, t.startLocation?.latitude, t.startLocation?.longitude);
String _to(Trip t) =>
    _place(t.endAddress, t.endLocation?.latitude, t.endLocation?.longitude);

String _distance(Trip t) {
  final m = tripDistanceMeters(t);
  if (m == null) return '–';
  return m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';
}

List<(String, String)> _stats(TripExport e) => [
      ('${e.trips.length}', e.trips.length == 1 ? 'TRIP' : 'TRIPS'),
      (formatDuration(e.totalMs, e.units), 'TIME TRACKED'),
      (formatDuration(e.averageMs, e.units), 'AVERAGE'),
      ('${e.distanceKm.toStringAsFixed(1)} km', 'DISTANCE'),
    ];

// ------------------------------------------------------------------- text

/// Plain text for messages and notes. Plain text cannot carry colours or
/// fonts, so it follows the same structure and wording as the image and PDF.
String tripsAsText(TripExport e) {
  final b = StringBuffer()
    ..writeln('TIMEME · ${e.title.toUpperCase()}')
    ..writeln(e.dateRange)
    ..writeln()
    ..writeln(_stats(e).map((s) => '${_cap(s.$2)}: ${s.$1}').join('\n'));
  for (var i = 0; i < e.trips.length; i++) {
    final t = e.trips[i];
    b
      ..writeln()
      ..writeln('${i + 1}. ${_day(t.startAt)}, ${_time(t.startAt)}–'
          '${_time(t.endAt)} · ${modeLabel(t.mode)}'
          '${t.autoTracked ? ' (automatic)' : ''}')
      ..writeln('   ${formatDuration(t.durationMs, e.units)} · ${_distance(t)}'
          '${t.lapCheckpointsMs.isEmpty ? '' : ' · ${t.lapCheckpointsMs.length} laps'}')
      ..writeln('   From ${_from(t)} to ${_to(t)}');
  }
  b
    ..writeln()
    ..writeln('$_tagline Exported from TimeMe on ${_date(e.exportedAt.millisecondsSinceEpoch)}.');
  return b.toString();
}

String _cap(String label) =>
    label[0] + label.substring(1).toLowerCase();

// ------------------------------------------------------------------ image

/// A PNG card in the brand fonts and the given palette (the app's current
/// light or dark look). Shows up to [maxRows] trips.
Future<Uint8List> tripsAsPng(TripExport e, AppPalette p,
    {int maxRows = 12}) async {
  const w = 1080.0, pad = 56.0, inner = w - pad * 2;
  final rows = e.trips.take(maxRows).toList();
  final more = e.trips.length - rows.length;
  const headerH = 300.0, statsH = 170.0, rowH = 150.0, gap = 28.0;
  final listH = rows.isEmpty ? 120.0 : rows.length * (rowH + 18);
  final h = pad +
      headerH +
      gap +
      statsH +
      gap +
      listH +
      (more > 0 ? 60 : 0) +
      gap +
      170;

  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = p.page);
  c.drawRect(
    Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.8, -0.85),
        radius: 0.9,
        colors: [p.chromeGlow, p.chromeGlow.withAlpha(0)],
      ).createShader(Rect.fromLTWH(0, 0, w, w)),
  );

  // Header card.
  var y = pad;
  c.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(pad, y, inner, headerH), const Radius.circular(40)),
      Paint()..color = p.hero);
  _text(c, 'TIMEME', Offset(pad + 48, y + 44), inner - 96,
      family: AppFonts.logo,
      size: 34,
      weight: FontWeight.w700,
      color: p.heroAccent,
      spacing: 8);
  _text(c, e.title, Offset(pad + 48, y + 98), inner - 96,
      family: AppFonts.display,
      size: 84,
      weight: FontWeight.w600,
      color: p.onHero);
  _text(c, e.dateRange, Offset(pad + 48, y + 214), inner - 96,
      family: AppFonts.body, size: 32, color: p.heroMuted);
  y += headerH + gap;

  // Stat tiles.
  final stats = _stats(e);
  const tileGap = 18.0;
  final tileW = (inner - tileGap * 3) / 4;
  for (var i = 0; i < stats.length; i++) {
    final x = pad + i * (tileW + tileGap);
    final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, tileW, statsH), const Radius.circular(28));
    c.drawRRect(r, Paint()..color = p.card);
    c.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = p.line);
    _text(c, stats[i].$1, Offset(x + 22, y + 36), tileW - 44,
        family: AppFonts.ui,
        size: 40,
        weight: FontWeight.w600,
        color: p.text);
    _text(c, stats[i].$2, Offset(x + 22, y + 104), tileW - 44,
        family: AppFonts.logo,
        size: 20,
        weight: FontWeight.w500,
        color: p.muted,
        spacing: 3);
  }
  y += statsH + gap;

  // Trip rows.
  if (rows.isEmpty) {
    _text(c, 'No trips recorded yet.', Offset(pad, y + 30), inner,
        family: AppFonts.body, size: 32, color: p.muted);
  }
  for (final t in rows) {
    final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(pad, y, inner, rowH), const Radius.circular(28));
    c.drawRRect(r, Paint()..color = p.card);
    c.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = p.line);
    // Mode chip.
    final chip = modeLabel(t.mode).toUpperCase();
    final chipPara = _para(chip, 300,
        family: AppFonts.logo,
        size: 20,
        weight: FontWeight.w600,
        color: p.text,
        spacing: 2);
    final chipW = chipPara.maxIntrinsicWidth + 32;
    c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(pad + 28, y + 26, chipW, 40),
            const Radius.circular(20)),
        Paint()..color = p.highlight);
    c.drawParagraph(chipPara, Offset(pad + 44, y + 32));
    _text(c, '${_day(t.startAt)}, ${_time(t.startAt)}–${_time(t.endAt)}',
        Offset(pad + 28 + chipW + 18, y + 26), inner - chipW - 300,
        family: AppFonts.body,
        size: 30,
        weight: FontWeight.w600,
        color: p.text);
    _text(c, 'From ${_from(t)} to ${_to(t)} · ${_distance(t)}',
        Offset(pad + 28, y + 88), inner - 300,
        family: AppFonts.body, size: 24, color: p.muted);
    _text(c, formatDuration(t.durationMs, e.units),
        Offset(pad + inner - 268, y + 44), 240,
        family: AppFonts.ui,
        size: 46,
        weight: FontWeight.w600,
        color: p.accent,
        align: TextAlign.right);
    y += rowH + 18;
  }
  if (rows.isEmpty) y += listH;
  if (more > 0) {
    _text(c, '+ $more more ${more == 1 ? 'trip' : 'trips'} in the PDF or text export',
        Offset(pad, y + 6), inner,
        family: AppFonts.body, size: 26, color: p.muted, italic: true);
    y += 60;
  }

  // Footer.
  y += gap;
  c.drawLine(Offset(pad, y), Offset(w - pad, y),
      Paint()
        ..color = p.line
        ..strokeWidth = 2);
  _text(c, _tagline, Offset(pad, y + 30), inner,
      family: AppFonts.display,
      size: 52,
      weight: FontWeight.w600,
      color: p.textSoft,
      italic: true,
      align: TextAlign.center);
  _text(c, 'Exported from TimeMe on ${_date(e.exportedAt.millisecondsSinceEpoch)}',
      Offset(pad, y + 104), inner,
      family: AppFonts.body, size: 22, color: p.muted, align: TextAlign.center);

  final image = await recorder.endRecording().toImage(w.toInt(), h.ceil());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

ui.Paragraph _para(String text, double width,
    {required String family,
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    bool italic = false,
    double spacing = 0,
    TextAlign align = TextAlign.left}) {
  final b = ui.ParagraphBuilder(
      ui.ParagraphStyle(textAlign: align, maxLines: 1, ellipsis: '…'))
    ..pushStyle(ui.TextStyle(
      color: color,
      fontFamily: family,
      fontSize: size,
      fontWeight: weight,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      letterSpacing: spacing,
    ))
    ..addText(text);
  return b.build()..layout(ui.ParagraphConstraints(width: width));
}

void _text(Canvas c, String text, Offset at, double width,
    {required String family,
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    bool italic = false,
    double spacing = 0,
    TextAlign align = TextAlign.left}) {
  c.drawParagraph(
      _para(text, width,
          family: family,
          size: size,
          color: color,
          weight: weight,
          italic: italic,
          spacing: spacing,
          align: align),
      at);
}

// -------------------------------------------------------------------- PDF

/// An A4 report in the brand fonts and the light palette (paper is light,
/// so the PDF prints well whatever mode the app is in). Lists every trip.
Future<Uint8List> tripsAsPdf(TripExport e) async {
  const p = AppPalette.light;
  PdfColor col(Color c) => PdfColor.fromInt(c.toARGB32());
  Future<pw.Font> font(String file) async =>
      pw.Font.ttf(await rootBundle.load('assets/fonts/$file'));

  final logo = await font('Oswald-700.ttf');
  final ui600 = await font('Oswald-600.ttf');
  final ui500 = await font('Oswald-500.ttf');
  final display = await font('NotoSerifDisplay-ExtraCondensed-600.ttf');
  final displayItalic =
      await font('NotoSerifDisplay-ExtraCondensed-600-Italic.ttf');
  final body = await font('NotoSerif-400.ttf');
  final bodyBold = await font('NotoSerif-600.ttf');

  pw.TextStyle st(pw.Font f, double size, Color c, {double spacing = 0}) =>
      pw.TextStyle(
          font: f, fontSize: size, color: col(c), letterSpacing: spacing);

  final doc = pw.Document(title: 'TimeMe ${e.title}', author: 'TimeMe');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
    theme: pw.ThemeData.withFont(base: body, bold: bodyBold),
    footer: (context) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: col(p.line)))),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(_tagline, style: st(displayItalic, 13, p.textSoft)),
          pw.Text(
              'Exported ${_date(e.exportedAt.millisecondsSinceEpoch)} · page '
              '${context.pageNumber} of ${context.pagesCount}',
              style: st(body, 8.5, p.muted)),
        ],
      ),
    ),
    build: (context) => [
      // Header band.
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.fromLTRB(22, 18, 22, 18),
        decoration: pw.BoxDecoration(
            color: col(p.hero),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(14))),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('TIMEME', style: st(logo, 12, p.heroAccent, spacing: 3)),
            pw.SizedBox(height: 4),
            pw.Text(e.title, style: st(display, 30, p.onHero)),
            pw.SizedBox(height: 2),
            pw.Text(e.dateRange, style: st(body, 11, p.heroMuted)),
          ],
        ),
      ),
      pw.SizedBox(height: 14),
      // Stat tiles.
      pw.Row(
        children: [
          for (final (i, s) in _stats(e).indexed) ...[
            if (i > 0) pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: pw.BoxDecoration(
                  color: col(p.card),
                  border: pw.Border.all(color: col(p.line)),
                  borderRadius:
                      const pw.BorderRadius.all(pw.Radius.circular(10)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(s.$1, style: st(ui600, 16, p.text)),
                    pw.SizedBox(height: 2),
                    pw.Text(s.$2, style: st(ui500, 7.5, p.muted, spacing: 1.5)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      pw.SizedBox(height: 16),
      if (e.trips.isEmpty)
        pw.Text('No trips recorded yet.', style: st(body, 11, p.muted))
      else
        pw.TableHelper.fromTextArray(
          headers: ['DATE', 'TIME', 'MODE', 'DURATION', 'DISTANCE', 'ROUTE'],
          data: [
            for (final t in e.trips)
              [
                _day(t.startAt),
                '${_time(t.startAt)}–${_time(t.endAt)}',
                modeLabel(t.mode) + (t.autoTracked ? ' (auto)' : ''),
                formatDuration(t.durationMs, e.units),
                _distance(t),
                '${_from(t)} to ${_to(t)}',
              ],
          ],
          headerStyle: st(ui600, 8.5, p.onHero, spacing: 1.2),
          headerDecoration: pw.BoxDecoration(color: col(p.hero)),
          cellStyle: st(body, 8.5, p.text),
          oddRowDecoration: pw.BoxDecoration(color: col(p.card)),
          rowDecoration: pw.BoxDecoration(color: col(p.page)),
          border: pw.TableBorder(
              horizontalInside: pw.BorderSide(color: col(p.line), width: 0.5)),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          columnWidths: {
            0: const pw.FixedColumnWidth(60),
            1: const pw.FixedColumnWidth(62),
            2: const pw.FixedColumnWidth(62),
            3: const pw.FixedColumnWidth(58),
            4: const pw.FixedColumnWidth(62),
            5: const pw.FlexColumnWidth(),
          },
          headerAlignment: pw.Alignment.centerLeft,
          cellAlignment: pw.Alignment.centerLeft,
          headerAlignments: {
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
          },
          cellAlignments: {
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
          },
        ),
    ],
  ));
  return doc.save();
}
