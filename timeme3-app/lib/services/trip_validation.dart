import '../models/trip.dart';

/// Result of checking a trip before it is saved (SRS 3.2 "Trip Recording and
/// Storage", 3.4 integrity constraints).
class TripValidation {
  const TripValidation(this.errors, {this.warnings = const []});

  /// Problems that make the record invalid; the trip must not be saved.
  final List<String> errors;

  /// Problems the user should know about; the trip is still saved.
  final List<String> warnings;

  bool get isValid => errors.isEmpty;
}

/// Thrown when a finished trip fails validation and was not saved.
class TripRejectedException implements Exception {
  const TripRejectedException(this.errors);
  final List<String> errors;
  @override
  String toString() => 'Trip not saved: ${errors.join(' ')}';
}

TripValidation validateTrip(Trip trip) {
  final errors = <String>[];
  final warnings = <String>[];
  if (trip.id.trim().isEmpty) errors.add('The trip has no ID.');
  if (trip.startAt <= 0) errors.add('The start time is missing.');
  if (trip.endAt <= 0) errors.add('The end time is missing.');
  if (trip.endAt <= trip.startAt) {
    errors.add('The end time is not after the start time.');
  }
  if (trip.durationMs < 1000) {
    errors.add('The travel time is shorter than one second.');
  }
  final start = trip.startLocation;
  final end = trip.endLocation;
  if (start == null) {
    errors.add('The start location is missing.');
  } else if (!start.isValid) {
    errors.add('The start location is outside valid coordinates.');
  }
  if (end == null) {
    errors.add('The end location is missing.');
  } else if (!end.isValid) {
    errors.add('The end location is outside valid coordinates.');
  }
  if (trip.exceedsMaxDuration) {
    warnings.add('This trip lasted more than 24 hours.');
  }
  if (trip.clockAdjusted) {
    warnings.add('The device clock changed during this trip.');
  }
  return TripValidation(errors, warnings: warnings);
}

/// True when [trip] duplicates one already in [existing]: same ID, or a
/// start time within [toleranceMs] in the same mode.
bool isDuplicateTrip(Trip trip, Iterable<Trip> existing,
    {int toleranceMs = 1000}) {
  for (final other in existing) {
    if (other.id == trip.id) return true;
    if ((other.startAt - trip.startAt).abs() <= toleranceMs &&
        other.mode == trip.mode) {
      return true;
    }
  }
  return false;
}

/// Returns an ID that does not appear in [existingIds], adding a numeric
/// suffix when needed.
String uniqueTripId(String base, Set<String> existingIds) {
  if (!existingIds.contains(base)) return base;
  var suffix = 2;
  while (existingIds.contains('$base-$suffix')) {
    suffix++;
  }
  return '$base-$suffix';
}

/// Merges two trip lists, keeping one copy per ID and per start time
/// (primary wins). Records are not re-validated here: older stored trips that
/// predate stricter rules are kept rather than silently deleted. Result is
/// sorted newest first.
List<Trip> mergeTrips(Iterable<Trip> primary, Iterable<Trip> secondary) {
  final result = <Trip>[];
  final ids = <String>{};
  final starts = <String>{};
  for (final trip in [...primary, ...secondary]) {
    final startKey = '${trip.mode}@${trip.startAt}';
    if (ids.contains(trip.id) || starts.contains(startKey)) continue;
    ids.add(trip.id);
    starts.add(startKey);
    result.add(trip);
  }
  result.sort((a, b) => b.startAt.compareTo(a.startAt));
  return result;
}

/// Removes trips older than [retentionDays] (0 keeps everything).
List<Trip> applyRetention(List<Trip> trips, int retentionDays, int nowMs) {
  if (retentionDays <= 0) return trips;
  final cutoff = nowMs - retentionDays * Duration.millisecondsPerDay;
  return trips.where((trip) => trip.startAt >= cutoff).toList();
}
