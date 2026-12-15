import 'package:flutter/foundation.dart';

/// Lightweight playback diagnostics: one line per lifecycle event, tagged
/// with a per-request id so events from different loads never mix.
///
/// Debug-only by default — in release builds every call is a no-op (the
/// `kDebugMode` check folds away). Test code may install [sink] to capture
/// lines. Callers must never pass URLs, titles, or query parameters: only
/// source ids, hosts, and durations are logged.
class PlaybackDiagnostics {
  PlaybackDiagnostics._();

  static final PlaybackDiagnostics instance = PlaybackDiagnostics._();

  /// Test hook: when set, lines go here instead of [debugPrint] and logging
  /// is enabled even outside debug builds.
  void Function(String message)? sink;

  bool get _enabled => sink != null || kDebugMode;

  void log(
    int requestId,
    String event, {
    String? sourceId,
    Duration? elapsed,
    String? detail,
  }) {
    if (!_enabled) return;
    final StringBuffer line = StringBuffer('[playback #$requestId] $event');
    if (sourceId != null && sourceId.isNotEmpty) line.write(' source=$sourceId');
    if (elapsed != null) line.write(' elapsedMs=${elapsed.inMilliseconds}');
    if (detail != null && detail.isNotEmpty) line.write(' $detail');
    final String message = line.toString();
    final void Function(String)? capture = sink;
    if (capture != null) {
      capture(message);
    } else {
      debugPrint(message);
    }
  }
}
