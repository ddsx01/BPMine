import 'package:flutter/foundation.dart';

enum LogLevel { info, warn, error }

class LogEntry {
  final DateTime time;
  final LogLevel level;
  final String message;

  const LogEntry({
    required this.time,
    required this.level,
    required this.message,
  });

  String format() {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    final ss = time.second.toString().padLeft(2, '0');
    final ms = time.millisecond.toString().padLeft(3, '0');
    final tag = switch (level) {
      LogLevel.info => 'INFO',
      LogLevel.warn => 'WARN',
      LogLevel.error => 'ERROR',
    };
    return '$hh:$mm:$ss.$ms [$tag] $message';
  }
}

/// Thread-safe ring buffer holding the last [capacity] log entries.
class LogBuffer extends ChangeNotifier {
  LogBuffer({this.capacity = 1000});

  final int capacity;
  final List<LogEntry> _entries = <LogEntry>[];

  List<LogEntry> get entries => List.unmodifiable(_entries);

  void info(String message) => _add(LogLevel.info, message);
  void warn(String message) => _add(LogLevel.warn, message);
  void error(String message) => _add(LogLevel.error, message);

  void _add(LogLevel level, String message) {
    final entry = LogEntry(
      time: DateTime.now(),
      level: level,
      message: message,
    );
    if (_entries.length >= capacity) {
      _entries.removeAt(0);
    }
    _entries.add(entry);
    debugPrint(entry.format());
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  String formatAll({int? maxLines}) {
    if (_entries.isEmpty) return '';
    final list = (maxLines != null && _entries.length > maxLines)
        ? _entries.sublist(_entries.length - maxLines)
        : _entries;
    return list.map((e) => e.format()).join('\n');
  }
}
