import 'point_data.dart';
import 'transport_modes.dart';

/// Longest duration the SRS accepts as a normal trip (24 hours).
const maxTripDurationMs = 24 * 60 * 60 * 1000;

/// A completed, stored trip from Location A to Location B.
///
/// JSON keys are stable: new fields are optional so older stored trips and
/// cloud snapshots keep loading.
class Trip {
  const Trip({
    required this.id,
    required this.startAt,
    required this.endAt,
    required this.durationMs,
    required this.mode,
    this.autoTracked = false,
    this.startLocation,
    this.endLocation,
    this.lapCheckpointsMs = const [],
    this.lapPoints = const [],
    this.startAddress,
    this.endAddress,
    this.clockAdjusted = false,
    this.gpsGaps = 0,
    this.path = const [],
  });

  final String id;
  final int startAt;
  final int endAt;
  final int durationMs;
  final String mode;
  final bool autoTracked;
  final PointData? startLocation;
  final PointData? endLocation;
  final List<int> lapCheckpointsMs;

  /// Location where each lap was recorded (same order as [lapCheckpointsMs]).
  /// May be shorter than [lapCheckpointsMs] for older trips.
  final List<PointData> lapPoints;
  final String? startAddress;
  final String? endAddress;

  /// The device clock changed during the trip, so the wall-clock times may be
  /// inaccurate.
  final bool clockAdjusted;

  /// Number of times the GPS signal was lost during the trip.
  final int gpsGaps;

  /// Sampled route, stored only when the user enabled "Save route path".
  final List<PointData> path;

  int get durationSeconds => (durationMs / 1000).round();
  bool get exceedsMaxDuration => durationMs > maxTripDurationMs;

  Trip copyWith({
    String? startAddress,
    String? endAddress,
    String? mode,
  }) =>
      Trip(
        id: id,
        startAt: startAt,
        endAt: endAt,
        durationMs: durationMs,
        mode: mode ?? this.mode,
        autoTracked: autoTracked,
        startLocation: startLocation,
        endLocation: endLocation,
        lapCheckpointsMs: lapCheckpointsMs,
        lapPoints: lapPoints,
        startAddress: startAddress ?? this.startAddress,
        endAddress: endAddress ?? this.endAddress,
        clockAdjusted: clockAdjusted,
        gpsGaps: gpsGaps,
        path: path,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'startAt': startAt,
        'endAt': endAt,
        'startIso': DateTime.fromMillisecondsSinceEpoch(startAt, isUtc: true)
            .toIso8601String(),
        'endIso': DateTime.fromMillisecondsSinceEpoch(endAt, isUtc: true)
            .toIso8601String(),
        'durationMs': durationMs,
        'mode': mode,
        'autoTracked': autoTracked,
        'startLocation': startLocation?.toJson(),
        'endLocation': endLocation?.toJson(),
        'lapCheckpointsMs': lapCheckpointsMs,
        if (lapPoints.isNotEmpty)
          'lapPoints': lapPoints.map((point) => point.toJson()).toList(),
        if (startAddress != null) 'startAddress': startAddress,
        if (endAddress != null) 'endAddress': endAddress,
        if (clockAdjusted) 'clockAdjusted': true,
        if (gpsGaps > 0) 'gpsGaps': gpsGaps,
        if (path.isNotEmpty) 'path': path.map((point) => point.toJson()).toList(),
      };

  /// Throws [FormatException] or [TypeError] when a required field is missing
  /// or has the wrong type. Callers that load many records should catch per
  /// record (see `TripStore.decodeTrips`).
  factory Trip.fromJson(Map<String, dynamic> json) {
    final storedMode = json['mode'] as String? ?? 'walking';
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Trip is missing an id.');
    }
    return Trip(
      id: id,
      startAt: _requiredInt(json, 'startAt'),
      endAt: _requiredInt(json, 'endAt'),
      durationMs: _requiredInt(json, 'durationMs'),
      mode: normalizeTransportMode(storedMode),
      autoTracked: json['autoTracked'] as bool? ?? storedMode == 'automatic',
      startLocation: PointData.tryParse(json['startLocation']),
      endLocation: PointData.tryParse(json['endLocation']),
      lapCheckpointsMs: _intList(json['lapCheckpointsMs']),
      lapPoints: PointData.parseList(json['lapPoints']),
      startAddress: json['startAddress'] as String?,
      endAddress: json['endAddress'] as String?,
      clockAdjusted: json['clockAdjusted'] as bool? ?? false,
      gpsGaps: (json['gpsGaps'] as num?)?.toInt() ?? 0,
      path: PointData.parseList(json['path']),
    );
  }
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is num && value.isFinite) return value.toInt();
  throw FormatException('Trip field "$key" is missing or invalid.');
}

List<int> _intList(Object? value) => (value is List ? value : const [])
    .whereType<num>()
    .map((item) => item.toInt())
    .toList();
