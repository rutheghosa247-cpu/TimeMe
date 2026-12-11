import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/trip.dart';
import '../services/trip_export.dart';
import '../theme/app_fonts.dart';
import '../theme/app_palette.dart';

/// Bottom sheet offering the [trips] as text, an image or a PDF, then
/// hands the result to the system share sheet (save, message, email...).
/// Works for signed-in and signed-out users alike.
Future<void> showTripExportSheet(
  BuildContext context, {
  required String title,
  required List<Trip> trips,
  required String units,
}) {
  final export = TripExport(title: title, trips: trips, units: units);
  final p = AppTheme.palette;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: p.card,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('EXPORT',
                style: TextStyle(
                    color: p.muted,
                    fontFamily: AppFonts.logo,
                    fontSize: 12,
                    letterSpacing: 3)),
            const SizedBox(height: 4),
            Text(title,
                style: TextStyle(
                    color: p.text,
                    fontFamily: AppFonts.display,
                    fontSize: 30,
                    fontWeight: FontWeight.w600)),
            Text(
              trips.isEmpty
                  ? 'No trips to export yet.'
                  : '${trips.length} ${trips.length == 1 ? 'trip' : 'trips'} · ${export.dateRange}',
              style: TextStyle(color: p.muted),
            ),
            const SizedBox(height: 14),
            for (final format in _Format.values)
              _FormatTile(
                format: format,
                enabled: trips.isNotEmpty,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _run(context, export, format);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

enum _Format { text, image, pdf }

class _FormatTile extends StatelessWidget {
  const _FormatTile(
      {required this.format, required this.enabled, required this.onTap});

  final _Format format;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.palette;
    final (icon, label, detail) = switch (format) {
      _Format.text => (
          Icons.notes_rounded,
          'Text',
          'A plain summary to paste into a message or note'
        ),
      _Format.image => (
          Icons.image_outlined,
          'Image',
          'A picture card in TimeMe colours, ready to share'
        ),
      _Format.pdf => (
          Icons.picture_as_pdf_outlined,
          'PDF',
          'A printable report with every trip'
        ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: p.panel,
        borderRadius: BorderRadius.circular(18),
        child: ListTile(
          enabled: enabled,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          leading: CircleAvatar(
            backgroundColor: p.accentSoft,
            child: Icon(icon, color: p.textSoft),
          ),
          title: Text(label,
              style: TextStyle(
                  color: p.text,
                  fontFamily: AppFonts.ui,
                  fontSize: 18,
                  fontWeight: FontWeight.w600)),
          subtitle: Text(detail, style: TextStyle(color: p.muted)),
          trailing: Icon(Icons.ios_share, color: p.muted),
          onTap: onTap,
        ),
      ),
    );
  }
}

Future<void> _run(BuildContext context, TripExport export, _Format format) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    switch (format) {
      case _Format.text:
        await Share.share(tripsAsText(export),
            subject: 'TimeMe ${export.title}');
      case _Format.image:
        final png = await tripsAsPng(export, AppTheme.palette);
        await Share.shareXFiles([
          XFile.fromData(png,
              mimeType: 'image/png', name: '${export.fileStem}.png'),
        ], subject: 'TimeMe ${export.title}',
            // Android ignores XFile.name for in-memory files.
            fileNameOverrides: ['${export.fileStem}.png']);
      case _Format.pdf:
        messenger?.showSnackBar(
            const SnackBar(content: Text('Preparing your PDF…')));
        final pdf = await tripsAsPdf(export);
        messenger?.hideCurrentSnackBar();
        await Share.shareXFiles([
          XFile.fromData(pdf,
              mimeType: 'application/pdf', name: '${export.fileStem}.pdf'),
        ], subject: 'TimeMe ${export.title}',
            fileNameOverrides: ['${export.fileStem}.pdf']);
    }
  } catch (error) {
    messenger?.showSnackBar(
        SnackBar(content: Text('Could not export: $error')));
  }
}
