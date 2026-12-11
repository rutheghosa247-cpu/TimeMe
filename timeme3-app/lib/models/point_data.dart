import 'package:latlong2/latlong.dart';

/// A geographic coordinate as stored in trip records.
class PointData {
  const PointData(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  LatLng get latLng => LatLng(latitude, longitude);

  /// True when both coordinates are finite and inside the valid
  /// latitude (-90..90) and longitude (-180..180) ranges.
  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;

  Map<String, dynamic> toJson() =>
      {'latitude': latitude, 'longitude': longitude};

  factory PointData.fromJson(Map<String, dynamic> json) => PointData(
        (json['latitude'] as num).toDouble(),
        (json['longitude'] as num).toDouble(),
      );

  /// Parses an optional point; returns null for missing or malformed values
  /// instead of throwing.
  static PointData? tryParse(Object? value) {
    if (value is! Map) return null;
    final lat = value['latitude'];
    final lng = value['longitude'];
    if (lat is! num || lng is! num) return null;
    return PointData(lat.toDouble(), lng.toDouble());
  }

  static List<PointData> parseList(Object? value) {
    if (value is! List) return const [];
    return value.map(tryParse).whereType<PointData>().toList();
  }

  @override
  bool operator ==(Object other) =>
      other is PointData &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);
}
