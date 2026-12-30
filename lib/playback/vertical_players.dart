import 'dart:async';

import 'package:flutter/foundation.dart';

import 'playback_models.dart';
import 'player_controller.dart';
import 'sleep_timer.dart';
import 'source_manager.dart';

/// The two players of the vertical feed: one for the video on the screen, one
/// that already holds the next. There are never more, however long somebody
/// scrolls, and both are gone when the feed is closed.
class VerticalPlayers extends ChangeNotifier {
  VerticalPlayers({
    required this._create,
    required this._sources,
    required this._main,
    required this._sleep,
    required this._mayLoadAhead,
  }) {
    _main.addListener(_onMain);
    unawaited(_main.pause().catchError((Object _) {}));
  }

  /// Makes a player that asks [_sources] itself and waits to be told to play.
  final PlaybackController Function() _create;
  final SourceManager _sources;

  /// The player of the rest of Zentro. The two are never heard together.
  final PlaybackController _main;
  final SleepTimer _sleep;
  final bool Function() _mayLoadAhead;

  final List<PlaybackController> _players = <PlaybackController>[];
  PlaybackController? _current;
  String? _wanted;
  bool _muted = false;
  bool _disposed = false;

  /// Paused by the person, the sleep timer or the other player.
  bool _held = false;

  /// On the way from the end back to the start.
  bool _rewinding = false;

  PlaybackController? get current => _current;
  bool get muted => _muted;
  int get count => _players.length;

  /// The one that has [videoId], playing or waiting.
  PlaybackController? holding(String videoId) =>
      _players.where((PlaybackController p) => p.videoId == videoId).firstOrNull;

  /// Whether the picture of [videoId] is upright. Null when nobody could say:
  /// then the player finds out what is wrong with it.
  Future<bool?> isUpright(String videoId) async {
    try {
      final PlaybackSourceResult result = await _sources.resolve(videoId, ahead: _wanted != null && _wanted != videoId);
      return isUprightResult(result);
    } catch (_) {
      return null;
    }
  }

  static bool? isUprightResult(PlaybackSourceResult result) {
    final PlaybackQuality? picture = result.qualities
        .where((PlaybackQuality q) => (q.width ?? 0) > 0 && q.height > 0)
        .firstOrNull;
    return picture == null ? null : picture.height > picture.width!;
  }

  PlaybackController _free() {
    final PlaybackController? idle = _players.where((PlaybackController p) => p != _current).firstOrNull;
    if (idle != null) return idle;
    final PlaybackController made = _create();
    _players.add(made);
    _sleep.attach(made);
    unawaited(made.setMuted(_muted).catchError((Object _) {}));
    made.addListener(() => _onPlayer(made));
    return made;
  }

  /// Puts [videoId] on the screen.
  Future<void> show(String videoId) async {
    if (_disposed || _wanted == videoId) return;
    _wanted = videoId;
    _held = false;
    final PlaybackController? before = _current;
    final PlaybackController next = holding(videoId) ?? _free();
    _current = next;
    notifyListeners();
    if (before != null && before != next) unawaited(before.pause());
    if (_main.wantsToPlay) unawaited(_main.pause());
    if (next.videoId == videoId && next.snapshot.error == null) {
      if (next.snapshot.position > Duration.zero) await next.seek(Duration.zero);
      await next.play();
    } else {
      await next.load(videoId, play: true);
    }
  }

  /// Opens [videoId] in the other player, to start at once when its turn comes.
  Future<void> prepare(String videoId) async {
    if (_disposed || !_mayLoadAhead() || _wanted == null || holding(videoId) != null) return;
    await _free().load(videoId, play: false);
  }

  Future<void> toggle() async {
    final PlaybackController? player = _current;
    if (player == null) return;
    _held = player.wantsToPlay;
    if (_held) return player.pause();
    if (_main.wantsToPlay) unawaited(_main.pause());
    await player.play();
  }

  Future<void> hold() async {
    _held = true;
    await _current?.pause();
  }

  Future<void> resume() async {
    if (!_held) return;
    _held = false;
    await _current?.play();
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    notifyListeners();
    await Future.wait(<Future<void>>[for (final PlaybackController p in _players) p.setMuted(muted)]);
  }

  void _onMain() {
    // The queue or the notification has started something else.
    if (_main.snapshot.isPlaying && (_current?.wantsToPlay ?? false)) unawaited(hold());
  }

  void _onPlayer(PlaybackController player) {
    if (_disposed || player != _current) return;
    final PlaybackSnapshot s = player.snapshot;
    // Again from the start: the next one comes only when somebody asks for it.
    if (s.isEnded && !_rewinding && player.videoId != null && !_sleep.videoEnded(player.videoId!) && !_held) {
      unawaited(_again(player));
    }
    notifyListeners();
  }

  Future<void> _again(PlaybackController player) async {
    _rewinding = true;
    try {
      await player.seek(Duration.zero);
      if (!_disposed && player == _current && !_held) await player.play();
    } catch (_) {
      // It stays at its end.
    } finally {
      _rewinding = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _main.removeListener(_onMain);
    for (final PlaybackController p in _players) {
      _sleep.detach(p);
      p.dispose();
    }
    super.dispose();
  }
}
