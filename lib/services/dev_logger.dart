import 'package:flutter/foundation.dart';

/// Severity levels for in-app developer diagnostics.
enum LogLevel {
  debug('DBG'),
  info('INFO'),
  warning('WARN'),
  error('ERR');

  const LogLevel(this.shortLabel);

  final String shortLabel;
}

/// Immutable log record captured by [DevLogger].
class DevLogEntry {
  const DevLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.details,
  });

  final int id;
  final DateTime timestamp;
  final LogLevel level;
  final String tag;
  final String message;
  final String? details;

  /// Formats timestamp as `HH:mm:ss.SSS` for compact log viewing.
  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }

  /// Single-line plain-text format suitable for clipboard export.
  String toPlainText() {
    final base = '[$formattedTime] [${level.shortLabel}] [$tag] $message';
    if (details == null || details!.isEmpty) return base;
    return '$base | $details';
  }
}

/// Bounded in-memory developer log store and runtime metrics tracker.
class DevLogger extends ChangeNotifier {
  DevLogger({this.maxEntries = 500});

  /// Shared singleton used across the application.
  static final DevLogger instance = DevLogger();

  final int maxEntries;
  final List<DevLogEntry> _entries = <DevLogEntry>[];
  int _nextId = 1;

  int _framesProcessed = 0;
  int _lastInferenceMs = 0;
  int _capturesCompleted = 0;
  int _printsCompleted = 0;
  int _errorCount = 0;

  List<DevLogEntry> get entries => List.unmodifiable(_entries);
  int get framesProcessed => _framesProcessed;
  int get lastInferenceMs => _lastInferenceMs;
  int get capturesCompleted => _capturesCompleted;
  int get printsCompleted => _printsCompleted;
  int get errorCount => _errorCount;

  /// Records a log entry and notifies listeners.
  void log(
    LogLevel level,
    String tag,
    String message, {
    String? details,
    DateTime? timestamp,
  }) {
    final entry = DevLogEntry(
      id: _nextId++,
      timestamp: timestamp ?? DateTime.now(),
      level: level,
      tag: tag,
      message: message,
      details: details,
    );

    if (level == LogLevel.error) {
      _errorCount += 1;
    }

    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }

    if (kDebugMode) {
      debugPrint(entry.toPlainText());
    }
    notifyListeners();
  }

  void debug(String tag, String message, {String? details}) =>
      log(LogLevel.debug, tag, message, details: details);

  void info(String tag, String message, {String? details}) =>
      log(LogLevel.info, tag, message, details: details);

  void warn(String tag, String message, {String? details}) =>
      log(LogLevel.warning, tag, message, details: details);

  void error(String tag, String message, {String? details}) =>
      log(LogLevel.error, tag, message, details: details);

  /// Updates live face-detection frame counters without always adding a log line.
  void recordFrameProcessed({required int inferenceMs}) {
    _framesProcessed += 1;
    _lastInferenceMs = inferenceMs;
    notifyListeners();
  }

  void recordCaptureCompleted() {
    _capturesCompleted += 1;
    notifyListeners();
  }

  void recordPrintCompleted() {
    _printsCompleted += 1;
    notifyListeners();
  }

  /// Returns entries filtered by optional [level] and substring [query], newest first.
  List<DevLogEntry> filteredEntries({
    LogLevel? level,
    String query = '',
  }) {
    final normalized = query.trim().toLowerCase();
    final matches = _entries.where((entry) {
      if (level != null && entry.level != level) {
        return false;
      }
      if (normalized.isEmpty) {
        return true;
      }
      return entry.tag.toLowerCase().contains(normalized) ||
          entry.message.toLowerCase().contains(normalized) ||
          (entry.details?.toLowerCase().contains(normalized) ?? false);
    }).toList();

    return matches.reversed.toList(growable: false);
  }

  /// Serializes all stored entries into a plain-text report.
  String exportAsText() {
    final buffer = StringBuffer()
      ..writeln('=== Face Print Booth Developer Logs ===')
      ..writeln(
        'Frames: $_framesProcessed | Last Inference: ${_lastInferenceMs}ms | '
        'Captures: $_capturesCompleted | Prints: $_printsCompleted | Errors: $_errorCount',
      )
      ..writeln('Entries: ${_entries.length}')
      ..writeln('');

    for (final entry in _entries) {
      buffer.writeln(entry.toPlainText());
    }
    return buffer.toString();
  }

  /// Clears stored log lines and error counter (keeps session capture/print totals).
  void clearLogs() {
    _entries.clear();
    _errorCount = 0;
    notifyListeners();
  }

  /// Resets all logs and session counters.
  void resetAll() {
    _entries.clear();
    _framesProcessed = 0;
    _lastInferenceMs = 0;
    _capturesCompleted = 0;
    _printsCompleted = 0;
    _errorCount = 0;
    notifyListeners();
  }
}
