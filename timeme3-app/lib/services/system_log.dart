import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Log categories from SRS 3.4 (SystemLog.LogType) plus notification and
/// clock events the SRS asks to record.
enum LogType { gps, sensor, storage, permission, notification, clock }

class LogEntry {
  const LogEntry({
    required this.id,
    required this.timestamp,
    required this.type,
    required this.message,
    this.tripId,
  });

  static const maxMessageLength = 500;

  final int id;
  final int timestamp;
  final LogType type;
  final String message;
  final String? tripId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp,
        'type': type.name,
        'message': message,
        if (tripId != null) 'tripId': tripId,
      };

  static LogEntry? tryParse(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final timestamp = value['timestamp'];
    final type = LogType.values
        .where((item) => item.name == value['type'])
        .firstOrNull;
    final message = value['message'];
    if (id is! num || timestamp is! num || type == null || message is! String) {
      return null;
    }
    return LogEntry(
      id: id.toInt(),
      timestamp: timestamp.toInt(),
      type: type,
      message: message,
      tripId: value['tripId'] as String?,
    );
  }
}

/// Pure list operations, kept separate so they can be unit-tested.
class LogBook {
  LogBook([List<LogEntry>? entries]) : entries = entries ?? [];

  static const maxEntries = 1000;
  static const retention = Duration(days: 30);

  final List<LogEntry> entries;

  LogEntry add(LogType type, String message,
      {String? tripId, required int nowMs}) {
    final trimmed = message.length > LogEntry.maxMessageLength
        ? message.substring(0, LogEntry.maxMessageLength)
        : message;
    final nextId = entries.isEmpty ? 1 : entries.last.id + 1;
    final entry = LogEntry(
      id: nextId,
      timestamp: nowMs,
      type: type,
      message: trimmed,
      tripId: tripId,
    );
    entries.add(entry);
    if (entries.length > maxEntries) {
      entries.removeRange(0, entries.length - maxEntries);
    }
    return entry;
  }

  /// Removes entries older than 30 days. Returns how many were removed.
  int purge(int nowMs) {
    final cutoff = nowMs - retention.inMilliseconds;
    final before = entries.length;
    entries.removeWhere((entry) => entry.timestamp < cutoff);
    return before - entries.length;
  }

  String encode() => jsonEncode(entries.map((entry) => entry.toJson()).toList());

  static LogBook decode(String? raw) {
    if (raw == null || raw.isEmpty) return LogBook();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return LogBook();
      return LogBook(decoded.map(LogEntry.tryParse).whereType<LogEntry>().toList());
    } catch (_) {
      return LogBook();
    }
  }
}

/// Persistent diagnostic log (SRS 3.4 SystemLog, 3.6.3 audit logs).
class SystemLog {
  SystemLog._(this._prefs, this._book);

  static const key = 'timeme.logs.v1';

  final SharedPreferences _prefs;
  final LogBook _book;
  Future<void> _writes = Future<void>.value();

  static Future<SystemLog> open(SharedPreferences prefs) async {
    final log = SystemLog._(prefs, LogBook.decode(prefs.getString(key)));
    if (log._book.purge(DateTime.now().millisecondsSinceEpoch) > 0) {
      await log._flush();
    }
    return log;
  }

  List<LogEntry> get entries => List.unmodifiable(_book.entries);

  void record(LogType type, String message, {String? tripId}) {
    _book.add(type, message,
        tripId: tripId, nowMs: DateTime.now().millisecondsSinceEpoch);
    _writes = _writes.then((_) => _flush());
  }

  Future<void> clear() async {
    _book.entries.clear();
    await _flush();
  }

  String exportText() => _book.entries
      .map((entry) =>
          '${DateTime.fromMillisecondsSinceEpoch(entry.timestamp).toIso8601String()}\t'
          '${entry.type.name.toUpperCase()}\t'
          '${entry.tripId ?? '-'}\t${entry.message}')
      .join('\n');

  Future<void> _flush() async {
    try {
      await _prefs.setString(key, _book.encode());
    } catch (_) {
      // Logging must never break the app.
    }
  }
}
