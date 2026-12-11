import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/trip.dart';

/// Result of decoding the stored trip list.
class TripDecodeResult {
  const TripDecodeResult({
    required this.trips,
    this.skippedRecords = const [],
    this.unreadable = false,
  });

  final List<Trip> trips;

  /// Raw records that could not be parsed. They are kept aside, never thrown
  /// away (see [TripStore.load]).
  final List<Object?> skippedRecords;

  /// The whole stored value could not be read as a list.
  final bool unreadable;

  int get skippedCount => skippedRecords.length;
}

/// Decodes stored trips one record at a time so a single corrupt record
/// cannot block the whole history (SRS 3.2 "ignore corrupted records").
TripDecodeResult decodeTrips(String? raw) {
  if (raw == null || raw.isEmpty) return const TripDecodeResult(trips: []);
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    return const TripDecodeResult(trips: [], unreadable: true);
  }
  if (decoded is! List) {
    return const TripDecodeResult(trips: [], unreadable: true);
  }
  final trips = <Trip>[];
  final skipped = <Object?>[];
  for (final item in decoded) {
    try {
      trips.add(Trip.fromJson(Map<String, dynamic>.from(item as Map)));
    } catch (_) {
      skipped.add(item);
    }
  }
  trips.sort((a, b) => b.startAt.compareTo(a.startAt));
  return TripDecodeResult(trips: trips, skippedRecords: skipped);
}

String encodeTrips(List<Trip> trips) =>
    jsonEncode(trips.map((trip) => trip.toJson()).toList());

class StorageFullException implements Exception {
  const StorageFullException();
  @override
  String toString() =>
      'This device is out of storage space. Free up space or delete old trips.';
}

class TripSaveException implements Exception {
  const TripSaveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Local trip persistence on top of shared_preferences with a backup copy,
/// retries, and protection against overwriting unreadable data.
class TripStore {
  TripStore(this._prefs, {this.maxAttempts = 3});

  static const tripsKey = 'timeme.trips.v1';
  static const backupKey = 'timeme.trips.backup.v1';
  static const quarantineKey = 'timeme.trips.quarantine.v1';

  final SharedPreferences _prefs;
  final int maxAttempts;

  /// Loads trips. Records that fail to parse, or a stored value that cannot be
  /// read at all, are copied to [quarantineKey] before anything else happens,
  /// so a later save never destroys them. If the main key is unreadable the
  /// backup copy is tried.
  Future<TripDecodeResult> load() async {
    final raw = _prefs.getString(tripsKey);
    var result = decodeTrips(raw);
    if (result.unreadable) {
      await _quarantine(raw);
      final backup = decodeTrips(_prefs.getString(backupKey));
      if (!backup.unreadable) {
        result = TripDecodeResult(
          trips: backup.trips,
          skippedRecords: backup.skippedRecords,
          unreadable: true,
        );
      }
    } else if (result.skippedRecords.isNotEmpty) {
      await _quarantine(jsonEncode(result.skippedRecords));
    }
    return result;
  }

  /// Saves trips. Copies the current stored value to [backupKey] first and
  /// retries up to [maxAttempts] times.
  Future<void> save(List<Trip> trips) async {
    final encoded = encodeTrips(trips);
    final current = _prefs.getString(tripsKey);
    if (current != null && !decodeTrips(current).unreadable) {
      try {
        await _prefs.setString(backupKey, current);
      } catch (_) {
        // A failed backup must not block saving the new trip.
      }
    }
    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        if (await _prefs.setString(tripsKey, encoded)) return;
        lastError = 'the device refused the write';
      } catch (error) {
        lastError = error;
        if (_looksLikeStorageFull(error)) throw const StorageFullException();
      }
    }
    throw TripSaveException(
        'Trip history could not be saved after $maxAttempts attempts: $lastError');
  }

  Future<void> clear() async {
    await _prefs.remove(tripsKey);
    await _prefs.remove(backupKey);
  }

  Future<void> _quarantine(String? raw) async {
    if (raw == null || raw.isEmpty) return;
    final existing = _prefs.getStringList(quarantineKey) ?? const [];
    if (existing.contains(raw)) return;
    try {
      await _prefs.setStringList(
          quarantineKey, [...existing.take(9), raw]);
    } catch (_) {
      // Best effort; loading must continue.
    }
  }
}

bool _looksLikeStorageFull(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('enospc') ||
      text.contains('no space') ||
      text.contains('disk full') ||
      text.contains('storage full') ||
      text.contains('quota');
}
