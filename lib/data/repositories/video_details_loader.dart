import 'dart:async';
import 'dart:collection';

import 'catalog_repository.dart';

/// Imported playlists and likes carry only video ids. This fills in titles for
/// the rows that are actually on screen, a few at a time.
class VideoDetailsLoader {
  VideoDetailsLoader(this._catalog, {required this._onLoaded});

  final CatalogRepository _catalog;

  /// Called when new details are in the database.
  final void Function() _onLoaded;

  static const int _parallel = 3;

  final Queue<String> _queue = Queue<String>();

  /// One attempt per session: removed videos never get a title.
  final Set<String> _asked = <String>{};
  int _running = 0;
  Timer? _notify;

  void request(String videoId) {
    if (videoId.isEmpty || !_asked.add(videoId)) return;
    _queue.add(videoId);
    _next();
  }

  void _next() {
    while (_running < _parallel && _queue.isNotEmpty) {
      _running++;
      unawaited(_load(_queue.removeFirst()));
    }
  }

  Future<void> _load(String id) async {
    try {
      await _catalog.video(id).timeout(const Duration(seconds: 20));
      // Lists reload once for several titles, not once for each.
      _notify ??= Timer(const Duration(milliseconds: 500), () {
        _notify = null;
        _onLoaded();
      });
    } catch (_) {
      // The row stays without a title; opening the video still works.
    } finally {
      _running--;
      _next();
    }
  }

  void dispose() {
    _queue.clear();
    _notify?.cancel();
  }
}
