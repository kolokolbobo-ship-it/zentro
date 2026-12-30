import 'dart:async';

import 'package:flutter/foundation.dart';

import 'player_controller.dart';

/// Pauses whatever plays after a chosen time, or when the video ends. For the
/// last ten seconds the sound goes quiet little by little.
///
/// It lives beside the players and not on a page, so it also works in the mini
/// player, in the background and with the screen off.
class SleepTimer extends ChangeNotifier {
  SleepTimer({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const Duration fadeLength = Duration(seconds: 10);
  static const Duration longest = Duration(hours: 12);

  final DateTime Function() _now;
  final List<PlaybackController> _players = <PlaybackController>[];
  final Map<PlaybackController, VoidCallback> _listeners = <PlaybackController, VoidCallback>{};

  Timer? _ticker;
  DateTime? _deadline;
  bool _untilEnd = false;
  double _fade = 1;
  String? _stoppedAt;
  int _shownSecond = -1;

  bool get isActive => _deadline != null || _untilEnd;
  bool get isUntilEnd => _untilEnd;

  /// Null while the timer is off or waits for the end of a video.
  Duration? get remaining {
    final DateTime? deadline = _deadline;
    if (deadline == null) return null;
    final Duration left = deadline.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Every player that can be heard takes part.
  void attach(PlaybackController player) {
    if (_listeners.containsKey(player)) return;
    void listener() => _onPlayer(player);
    _players.add(player);
    _listeners[player] = listener;
    player.addListener(listener);
    if (_fade < 1) unawaited(player.setFade(_fade));
  }

  void detach(PlaybackController player) {
    final VoidCallback? listener = _listeners.remove(player);
    if (listener == null) return;
    player.removeListener(listener);
    _players.remove(player);
  }

  void start(Duration time) {
    if (time <= Duration.zero) return cancel();
    _untilEnd = false;
    _stoppedAt = null;
    _deadline = _now().add(time > longest ? longest : time);
    _setFade(1);
    _tick();
    _startTicking();
    notifyListeners();
  }

  void startUntilEnd() {
    _deadline = null;
    _untilEnd = true;
    _stoppedAt = null;
    _ticker?.cancel();
    _ticker = null;
    _setFade(1);
    _players.forEach(_onPlayer);
    notifyListeners();
  }

  void extend(Duration time) => start((remaining ?? Duration.zero) + time);

  void cancel() {
    _deadline = null;
    _untilEnd = false;
    _ticker?.cancel();
    _ticker = null;
    _setFade(1);
    notifyListeners();
  }

  void _startTicking() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
  }

  void _tick() {
    final Duration? left = remaining;
    if (left == null) return;
    if (left == Duration.zero) {
      unawaited(_finish());
      return;
    }
    _setFade(_fadeAt(left));
    final int second = (left.inMilliseconds / 1000).ceil();
    if (second == _shownSecond) return;
    _shownSecond = second;
    notifyListeners();
  }

  static double _fadeAt(Duration left) =>
      left >= fadeLength ? 1 : left.inMilliseconds / fadeLength.inMilliseconds;

  void _onPlayer(PlaybackController player) {
    if (!_untilEnd) return;
    final PlaybackSnapshot s = player.snapshot;
    final String? id = s.videoId;
    if (id == null) return;
    if (s.isEnded) {
      videoEnded(id);
      return;
    }
    // A broadcast has no end to go quiet before.
    if (s.isLive || s.duration <= Duration.zero || !s.isPlaying) return;
    _setFade(_fadeAt((s.duration - s.position) * (1 / s.playingRate)));
  }

  /// Whether nothing may follow this video, asked before or after its end.
  bool stopsAfter(String videoId) => _untilEnd || _stoppedAt == videoId;

  /// Whoever would play the next video asks here first. True means that the
  /// timer has waited for this end, and nothing may follow.
  bool videoEnded(String videoId) {
    if (_untilEnd) {
      _untilEnd = false;
      _stoppedAt = videoId;
      unawaited(_finish());
      return true;
    }
    return _stoppedAt == videoId;
  }

  Future<void> _finish() async {
    _deadline = null;
    _untilEnd = false;
    _ticker?.cancel();
    _ticker = null;
    _setFade(0);
    notifyListeners();
    // First the pause, then the volume for the next time: the other way round
    // there would be a moment of full sound.
    await Future.wait(<Future<void>>[
      for (final PlaybackController p in _players)
        if (p.videoId != null) p.pause().catchError((Object _) {}),
    ]);
    if (!isActive) _setFade(1);
  }

  void _setFade(double fade) {
    if (fade == _fade) return;
    _fade = fade;
    for (final PlaybackController p in _players) {
      unawaited(p.setFade(fade).catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _listeners.forEach((PlaybackController p, VoidCallback l) => p.removeListener(l));
    super.dispose();
  }
}
