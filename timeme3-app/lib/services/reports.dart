import 'package:intl/intl.dart';

import '../models/trip.dart';
import 'movement.dart';

class TripReport {
  const TripReport({
    required this.title,
    required this.from,
    required this.to,
    required this.trips,
  });

  final String title;
  final DateTime from;
  final DateTime to;
  final List<Trip> trips;

  int get totalMs => trips.fold(0, (sum, trip) => sum + trip.durationMs);
  int get averageMs => trips.isEmpty ? 0 : totalMs ~/ trips.length;

  double get totalDistanceMeters =>
      trips.fold(0.0, (sum, trip) => sum + (tripDistanceMeters(trip) ?? 0));
}

/// Trips whose start falls in [from, to).
TripReport buildReport(
    String title, List<Trip> trips, DateTime from, DateTime to) {
  final fromMs = from.millisecondsSinceEpoch;
  final toMs = to.millisecondsSinceEpoch;
  final selected = trips
      .where((trip) => trip.startAt >= fromMs && trip.startAt < toMs)
      .toList()
    ..sort((a, b) => a.startAt.compareTo(b.startAt));
  return TripReport(title: title, from: from, to: to, trips: selected);
}

/// The calendar month before [now].
({DateTime from, DateTime to}) previousMonthRange(DateTime now) {
  final to = DateTime(now.year, now.month);
  final from = DateTime(to.year, to.month - 1);
  return (from: from, to: to);
}

/// Duration in the user's unit, formatted for the device locale.
String formatDuration(int milliseconds, String units, {String? locale}) {
  final seconds = (milliseconds / 1000).round().clamp(0, 1 << 52);
  final oneDecimal = NumberFormat('#,##0.0', locale);
  final whole = NumberFormat('#,##0', locale);
  return switch (units) {
    'seconds' => '${whole.format(seconds)} sec',
    'hours' => '${oneDecimal.format(seconds / 3600)} hr',
    _ => '${oneDecimal.format(seconds / 60)} min',
  };
}

String _csvField(Object? value) {
  final text = value?.toString() ?? '';
  if (text.contains(RegExp(r'[",\n\r]'))) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

/// CSV with one row per trip. Timestamps are ISO-8601.
String tripsToCsv(List<Trip> trips) {
  final buffer = StringBuffer()
    ..writeln([
      'trip_id',
      'start_iso',
      'end_iso',
      'duration_seconds',
      'mode',
      'auto_tracked',
      'start_latitude',
      'start_longitude',
      'end_latitude',
      'end_longitude',
      'start_address',
      'end_address',
      'distance_m',
      'laps',
      'clock_adjusted',
      'gps_gaps',
    ].join(','));
  for (final trip in trips) {
    final distance = tripDistanceMeters(trip);
    buffer.writeln([
      trip.id,
      DateTime.fromMillisecondsSinceEpoch(trip.startAt).toIso8601String(),
      DateTime.fromMillisecondsSinceEpoch(trip.endAt).toIso8601String(),
      trip.durationSeconds,
      trip.mode,
      trip.autoTracked,
      trip.startLocation?.latitude,
      trip.startLocation?.longitude,
      trip.endLocation?.latitude,
      trip.endLocation?.longitude,
      trip.startAddress,
      trip.endAddress,
      distance?.round(),
      trip.lapCheckpointsMs.length,
      trip.clockAdjusted,
      trip.gpsGaps,
    ].map(_csvField).join(','));
  }
  return buffer.toString();
}

/// Short plain-text summary suitable for sharing.
String reportSummaryText(TripReport report, String units) {
  final dates = DateFormat('d MMM yyyy');
  final lastDay = report.to.subtract(const Duration(milliseconds: 1));
  final km = report.totalDistanceMeters / 1000;
  return [
    'TimeMe ${report.title}',
    '${dates.format(report.from)} – ${dates.format(lastDay)}',
    'Trips: ${report.trips.length}',
    'Time tracked: ${formatDuration(report.totalMs, units)}',
    'Average trip: ${formatDuration(report.averageMs, units)}',
    'Distance: ${km.toStringAsFixed(1)} km',
  ].join('\n');
}
