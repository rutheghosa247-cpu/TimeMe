import 'dart:math' as math;

import '../models/point_data.dart';
import '../models/trip.dart';

/// Physical plausibility limits from SRS 3.1 (acceleration ±20 m/s²,
/// rotation ±360°/s).
const maxPlausibleAcceleration = 20.0;
const maxPlausibleRotationRadPerSec = 2 * math.pi;

double vectorMagnitude(double x, double y, double z) =>
    math.sqrt(x * x + y * y + z * z);

/// False for readings that are not finite or exceed the plausibility limits.
bool isPlausibleAcceleration(double x, double y, double z) {
  if (!x.isFinite || !y.isFinite || !z.isFinite) return false;
  return x.abs() <= maxPlausibleAcceleration &&
      y.abs() <= maxPlausibleAcceleration &&
      z.abs() <= maxPlausibleAcceleration;
}

bool isPlausibleRotation(double x, double y, double z) {
  if (!x.isFinite || !y.isFinite || !z.isFinite) return false;
  return x.abs() <= maxPlausibleRotationRadPerSec &&
      y.abs() <= maxPlausibleRotationRadPerSec &&
      z.abs() <= maxPlausibleRotationRadPerSec;
}

/// Great-circle distance in metres (haversine).
double distanceMeters(PointData a, PointData b) {
  const earthRadius = 6371000.0;
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final dLat = lat2 - lat1;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLng / 2), 2);
  return 2 * earthRadius * math.asin(math.min(1, math.sqrt(h)));
}

double pathLengthMeters(List<PointData> path) {
  var total = 0.0;
  for (var i = 1; i < path.length; i++) {
    total += distanceMeters(path[i - 1], path[i]);
  }
  return total;
}

/// Distance travelled on a trip: the saved path when there is one, otherwise
/// the straight line from start to end. Null when locations are missing.
double? tripDistanceMeters(Trip trip) {
  if (trip.path.length >= 2) return pathLengthMeters(trip.path);
  final start = trip.startLocation;
  final end = trip.endLocation;
  if (start == null || end == null) return null;
  return distanceMeters(start, end);
}

/// Average speed in km/h, or null when distance is unknown.
double? tripAverageSpeedKmh(Trip trip) {
  final meters = tripDistanceMeters(trip);
  if (meters == null || trip.durationMs <= 0) return null;
  return meters / 1000 / (trip.durationMs / 3600000);
}

/// Picks a transport mode from a typical (median) speed. Bus and car cannot be
/// told apart from speed alone, so faster trips are classified as car.
String classifyModeBySpeed(double medianKmh) {
  if (medianKmh < 7) return 'walking';
  if (medianKmh < 25) return 'cycling';
  return 'car';
}

double median(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = List<double>.of(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}

/// Adds [point] to a sampled path when it is at least [minSpacingMeters] from
/// the last sample, keeping at most [maxPoints] (older samples are thinned).
List<PointData> appendPathSample(List<PointData> path, PointData point,
    {double minSpacingMeters = 25, int maxPoints = 500}) {
  if (path.isNotEmpty && distanceMeters(path.last, point) < minSpacingMeters) {
    return path;
  }
  final next = [...path, point];
  if (next.length <= maxPoints) return next;
  // Drop every other point from the older half so the path keeps its shape.
  final half = next.length ~/ 2;
  return [
    for (var i = 0; i < half; i++)
      if (i.isEven) next[i],
    ...next.sublist(half),
  ];
}
