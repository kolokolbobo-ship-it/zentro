import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/local/daos/queue_dao.dart';
import '../data/youtube/models.dart';
import 'player_controller.dart';
import 'sleep_timer.dart';

/// What plays after the current video. It listens to the player itself, so it
/// goes on in the background and in the mini player, with no page open.
class PlayQueue extends ChangeNotifier {
  PlayQueue({
    required this._player,
    required this._store,
    required this._sleep,
    required this._open,
    this._onFinished,
    this._onProgress,
    this._onStarted,
    this._isOnline,
    this._isHere,
  }) {
    _player.addListener(_onPlayer);
    restored = restore();
  }

  /// So many videos in a row that do not play mean that something else is wrong.
  static const int _mostSkips = 3;

  final PlaybackController _player;
  final QueueDao _store;
  final SleepTimer _sleep;
  final Future<void> Function(String videoId) _open;

  /// The last second of a video was reached.
  final Future<void> Function(String videoId, Duration duration)? _onFinished;
  /// Now and then while a video of the queue plays: there may be no page open
  /// that would keep the place.
  final void Function(String videoId, Duration position, Duration duration)? _onProgress;
  int _told = 0;
  final void Function(Video video)? _onStarted;
  final bool Function()? _isOnline;

  /// Whether a video can be played without a connection.
  final Future<bool> Function(String videoId)? _isHere;

  late final Future<void> restored;
  List<Video> _items = <Video>[];
  final List<Video> _past = <Video>[];
  Video? _started;
  String? _seen;
  String? _ended;
  bool _advancing = false;
  int _skips = 0;
  bool _changed = false;
  bool _disposed = false;
  Future<void> _saving = Future<void>.value();
  final StreamController<Video> _skipped = StreamController<Video>.broadcast();

  List<Video> get items => List<Video>.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;

  /// The video that this queue put into the player last.
  String? get startedId => _started?.id;

  /// Videos that were passed over because nobody could play them.
  Stream<Video> get skipped => _skipped.stream;

  /// Between two videos. The phone must not take this for the end: it would
  /// put the app to sleep before the next one has loaded.
  bool get isAdvancing => _advancing;

  /// Whether another video follows the one that has just ended.
  bool willFollow(String videoId) => _items.isNotEmpty && !_sleep.stopsAfter(videoId);

  bool get canGoBack => _past.isNotEmpty;

  Future<void> restore() async {
    try {
      final List<Video> saved = await _store.all();
      // Something may have been added before the database answered.
      if (_disposed || _changed) return;
      _items = saved;
      notifyListeners();
    } catch (_) {
      // An empty queue is better than an app that does not open.
    }
  }

  /// A backup has taken the place of the library.
  Future<void> reload() {
    _changed = false;
    return restore();
  }

  Future<void> playNext(Video video) => addAll(<Video>[video], next: true);
  Future<void> add(Video video) => addAll(<Video>[video]);

  /// A video that already waits moves to its new place.
  Future<void> addAll(List<Video> videos, {bool next = false}) async {
    final Map<String, Video> fresh = <String, Video>{for (final Video v in videos) v.id: v};
    if (fresh.isEmpty) return;
    _items.removeWhere((Video v) => fresh.containsKey(v.id));
    _items.insertAll(next ? 0 : _items.length, fresh.values);
    await _save(fresh.values);
  }

  Future<void> remove(String videoId) {
    _items.removeWhere((Video v) => v.id == videoId);
    return _save();
  }

  Future<void> move(int from, int to) {
    _items.insert(to, _items.removeAt(from));
    return _save();
  }

  /// Returns what was there, to bring it back.
  List<Video> clear() {
    final List<Video> before = _items;
    _items = <Video>[];
    unawaited(_save());
    return before;
  }

  /// Plays a video that waits; the others keep their order.
  Future<void> play(Video video) => _start(video);

  /// Puts [videos] in place of the queue and plays the first.
  Future<void> replaceAndPlay(List<Video> videos) async {
    if (videos.isEmpty) return;
    _items = <String, Video>{for (final Video v in videos) v.id: v}.values.toList();
    await _save(_items);
    await _start(_items.first);
  }

  Future<void> next() async {
    final Video? video = await _following();
    if (video != null) await _start(video);
  }

  /// Without a connection the first one that is on the device; those before it
  /// stay in the queue for later.
  Future<Video?> _following() async {
    if (_isHere == null || (_isOnline?.call() ?? true)) return _items.firstOrNull;
    for (final Video v in items) {
      if (await _isHere(v.id)) return v;
    }
    if (_advancing) {
      _advancing = false;
      if (!_disposed) notifyListeners();
    }
    return null;
  }

  /// The video before, or the beginning of this one.
  Future<void> previous() async {
    if (_past.isEmpty || _player.snapshot.position > const Duration(seconds: 5)) {
      await _player.seek(Duration.zero);
      return;
    }
    final Video before = _past.removeLast();
    final Video? now = _started;
    if (now != null && now.id == _player.videoId) _items.insert(0, now);
    await _start(before, remember: false);
  }

  Future<void> _start(Video video, {bool remember = true}) async {
    final Video? before = _current;
    if (remember && before != null && before.id != video.id) _past.add(before);
    if (_past.length > 50) _past.removeAt(0);
    _items.removeWhere((Video v) => v.id == video.id);
    _started = video;
    _advancing = true;
    _ended = null;
    notifyListeners();
    unawaited(_save());
    _onStarted?.call(video);
    try {
      await _open(video.id);
    } catch (_) {
      _advancing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Video? get _current {
    final String? id = _player.videoId;
    if (id == null) return null;
    return _started?.id == id ? _started : Video(id: id, title: '', channelId: '', channelTitle: '');
  }

  void _onPlayer() {
    final PlaybackSnapshot now = _player.snapshot;
    final String? id = now.videoId;
    if (id != _seen) {
      _seen = id;
      _ended = null;
      // Opened by hand from another place: it need not play a second time.
      if (id != null && _items.any((Video v) => v.id == id)) unawaited(remove(id));
      if (id == null) _advancing = false;
    }
    if (id == null) return;
    final int step = now.position.inSeconds ~/ 10;
    if (step != _told && step > 0 && _started?.id == id && !_advancing) _onProgress?.call(id, now.position, now.duration);
    _told = step;
    if (now.isPlaying) {
      _skips = 0;
      _ended = null;
      if (_advancing) {
        _advancing = false;
        notifyListeners();
      }
      return;
    }
    // Paused, or stopped by the sleep timer, before it began.
    if (_advancing && id == _started?.id && !now.isEnded && !_player.wantsToPlay) {
      _advancing = false;
      notifyListeners();
    }
    if (_ended == id) return;
    if (now.isEnded) {
      _ended = id;
      unawaited(_finish(id, now.duration));
    } else if (now.hasError && _started?.id == id) {
      _ended = id;
      _skip(_started!);
    }
  }

  Future<void> _finish(String id, Duration duration) async {
    final bool stop = _sleep.videoEnded(id);
    if (!stop && _items.isNotEmpty) _advancing = true;
    try {
      await _onFinished?.call(id, duration);
    } catch (_) {
      // The place in the history is not worth the next video.
    }
    if (stop || _disposed || _player.videoId != id) return;
    await next();
  }

  void _skip(Video video) {
    _advancing = false;
    if (!(_isOnline?.call() ?? true)) {
      unawaited(_goOnOffline(video));
      return;
    }
    if (_items.isEmpty || ++_skips > _mostSkips) {
      notifyListeners();
      return;
    }
    _skipped.add(video);
    unawaited(next());
  }

  /// The connection went away in the middle of [video]. It waits in the queue
  /// for better times, while what is on the device goes on.
  Future<void> _goOnOffline(Video video) async {
    final Video? next = _isHere == null ? null : await _following();
    if (next == null || _disposed || _player.videoId != video.id) {
      if (!_disposed) notifyListeners();
      return;
    }
    await _start(next);
    _items.insert(0, video);
    await _save();
  }

  Future<void> _save([Iterable<Video> fresh = const <Video>[]]) {
    _changed = true;
    notifyListeners();
    final List<String> ids = <String>[for (final Video v in _items) v.id];
    final List<Video> unknown = fresh.toList();
    // One after another, or an older list could be written last.
    return _saving = _saving.then((_) async {
      try {
        await _store.know(unknown);
        await _store.save(ids);
      } catch (_) {
        // The queue still works until the app is closed.
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _player.removeListener(_onPlayer);
    unawaited(_skipped.close());
    super.dispose();
  }
}
