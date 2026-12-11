import 'point_data.dart';
import 'transport_modes.dart';

/// The trip currently being tracked. Persisted on every update so it
/// survives the app being killed.
class ActiveTrip {
  const ActiveTrip({
    required this.id,
    required this.startAt,
    required this.mode,
    this.autoTracked = false,
    this.startLocation,
    this.endLocation,
    this.lapCheckpointsMs = const [],
    this.lapPoints = const [],
    this.clockAdjusted = false,
    this.gpsGaps = 0,
    this.gpsLostAt,
    this.permissionLostAt,
    this.path = const [],
  });

  final String id;
  final int startAt;
  final String mode;
  final bool autoTracked;
  final PointData? startLocation;
  final PointData? endLocation;
  final List<int> lapCheckpointsMs;
  final List<PointData> lapPoints;
  final bool clockAdjusted;
  final int gpsGaps;

  /// Epoch ms when the GPS signal was lost, null while the signal is good.
  final int? gpsLostAt;

  /// Epoch ms when location permission was revoked, null while granted.
  final int? permissionLostAt;
  final List<PointData> path;

  ActiveTrip copyWith({
    String? mode,
    PointData? endLocation,
    bool? clockAdjusted,
    int? gpsGaps,
    int? Function()? gpsLostAt,
    int? Function()? permissionLostAt,
    List<PointData>? path,
    List<int>? lapCheckpointsMs,
    List<PointData>? lapPoints,
  }) =>
      ActiveTrip(
        id: id,
        startAt: startAt,
        mode: mode ?? this.mode,
        autoTracked: autoTracked,
        startLocation: startLocation,
        endLocation: endLocation ?? this.endLocation,
        lapCheckpointsMs: lapCheckpointsMs ?? this.lapCheckpointsMs,
        lapPoints: lapPoints ?? this.lapPoints,
        clockAdjusted: clockAdjusted ?? this.clockAdjusted,
        gpsGaps: gpsGaps ?? this.gpsGaps,
        gpsLostAt: gpsLostAt == null ? this.gpsLostAt : gpsLostAt(),
        permissionLostAt:
            permissionLostAt == null ? this.permissionLostAt : permissionLostAt(),
        path: path ?? this.path,
      );

  ActiveTrip withEnd(PointData? point) => ActiveTrip(
        id: id,
        startAt: startAt,
        mode: mode,
        autoTracked: autoTracked,
        startLocation: startLocation,
        endLocation: point,
        lapCheckpointsMs: lapCheckpointsMs,
        lapPoints: lapPoints,
        clockAdjusted: clockAdjusted,
        gpsGaps: gpsGaps,
        gpsLostAt: gpsLostAt,
        permissionLostAt: permissionLostAt,
        path: path,
      );

  ActiveTrip withLap(int elapsedMs, [PointData? point]) => copyWith(
        lapCheckpointsMs: [...lapCheckpointsMs, elapsedMs],
        lapPoints: point == null ? lapPoints : [...lapPoints, point],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'startAt': startAt,
        'mode': mode,
        'autoTracked': autoTracked,
        'startLocation': startLocation?.toJson(),
        'endLocation': endLocation?.toJson(),
        'lapCheckpointsMs': lapCheckpointsMs,
        if (lapPoints.isNotEmpty)
          'lapPoints': lapPoints.map((point) => point.toJson()).toList(),
        if (clockAdjusted) 'clockAdjusted': true,
        if (gpsGaps > 0) 'gpsGaps': gpsGaps,
        if (gpsLostAt != null) 'gpsLostAt': gpsLostAt,
        if (permissionLostAt != null) 'permissionLostAt': permissionLostAt,
        if (path.isNotEmpty) 'path': path.map((point) => point.toJson()).toList(),
      };

  factory ActiveTrip.fromJson(Map<String, dynamic> json) {
    final storedMode = json['mode'] as String? ?? 'walking';
    final id = json['id'];
    final startAt = json['startAt'];
    if (id is! String || startAt is! num) {
      throw const FormatException('The saved active trip is incomplete.');
    }
    return ActiveTrip(
      id: id,
      startAt: startAt.toInt(),
      mode: normalizeTransportMode(storedMode),
      autoTracked: json['autoTracked'] as bool? ?? storedMode == 'automatic',
      startLocation: PointData.tryParse(json['startLocation']),
      endLocation: PointData.tryParse(json['endLocation']),
      lapCheckpointsMs: (json['lapCheckpointsMs'] as List<dynamic>? ?? [])
          .whereType<num>()
          .map((value) => value.toInt())
          .toList(),
      lapPoints: PointData.parseList(json['lapPoints']),
      clockAdjusted: json['clockAdjusted'] as bool? ?? false,
      gpsGaps: (json['gpsGaps'] as num?)?.toInt() ?? 0,
      gpsLostAt: (json['gpsLostAt'] as num?)?.toInt(),
      permissionLostAt: (json['permissionLostAt'] as num?)?.toInt(),
      path: PointData.parseList(json['path']),
    );
  }
}
