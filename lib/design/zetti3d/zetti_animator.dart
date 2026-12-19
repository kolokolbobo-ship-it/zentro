import 'dart:math' as math;

import 'zetti_animation.dart';

/// What the animator drives: the GLB in the app, a fake in tests.
abstract interface class ZettiRig {
  double durationOf(ZettiAnimation animation);

  /// Samples [animation] at [time]; weight 0 removes it from the blend.
  void pose(ZettiAnimation animation, double time, double weight);
}

class _Track {
  _Track(this.animation, this.loop);

  final ZettiAnimation animation;
  bool loop;
  double time = 0;
  double weight = 0;
  double from = 0;
}

/// Plays Zetti's clips by name: cross-fades, priorities, looping, and a lively
/// idle to come back to. Blend weights always add up to one, so the bind pose
/// never leaks into a transition.
class ZettiAnimator {
  ZettiAnimator(this._rig, {math.Random? random, this.ambient = true, this.sleepAfter})
    : _random = random ?? math.Random() {
    _current = _Track(ZettiAnimation.idle, true)..weight = 1;
    _tracks.add(_current);
    _scheduleAmbient();
    _apply();
  }

  static const double _fadeSeconds = 0.22;

  final ZettiRig _rig;
  final math.Random _random;

  /// Whether idle is broken up with small glances around.
  final bool ambient;

  /// Uninterrupted idle time before Zetti dozes off; null keeps him awake.
  final Duration? sleepAfter;

  final List<_Track> _tracks = <_Track>[];
  late _Track _current;
  ZettiAnimation? _queued;
  bool _queuedLoop = false;
  double _fade = 1;
  double _untilAmbient = 0;
  double _quiet = 0;

  ZettiAnimation get current => _current.animation;

  bool get _asleep =>
      current == ZettiAnimation.sleep || current == ZettiAnimation.sleepLoop;

  /// Requests [animation]. Returns false when something more important is
  /// playing; [force] overrides that. [loop] defaults to the clip's own.
  bool play(ZettiAnimation animation, {bool? loop, bool force = false}) {
    if (!force && animation.priority.index < current.priority.index) return false;
    final bool repeat = loop ?? animation.loop;
    if (animation.priority != ZettiPriority.background) _quiet = 0;
    if (_asleep && !force && animation.priority.index < ZettiPriority.physical.index) {
      if (animation.priority == ZettiPriority.background) return false;
      if (animation != ZettiAnimation.wakeUp) _queue(animation, repeat);
      _start(ZettiAnimation.wakeUp, false);
      return true;
    }
    if (animation == current) {
      _current.loop = repeat;
      // Clips begin and end in the same pose: replaying after the end is
      // seamless, rewinding in the middle is not.
      if (!repeat) _queue(animation, false);
      return true;
    }
    _queued = null;
    _start(animation, repeat);
    return true;
  }

  /// Ends whatever is playing, whatever its rank, and goes back to idle.
  void rest() {
    _queued = null;
    _start(ZettiAnimation.idle, true);
  }

  void advance(double seconds) {
    final double dt = seconds.clamp(0.0, 0.1);
    for (final _Track track in _tracks) {
      final double length = _rig.durationOf(track.animation);
      track.time += dt;
      if (track.time >= length) track.time = track.loop ? track.time % length : length;
    }
    if (_fade < 1) {
      _fade = math.min(1, _fade + dt / _fadeSeconds);
      final double eased = _fade * _fade * (3 - 2 * _fade);
      for (final _Track track in _tracks) {
        final double target = identical(track, _current) ? 1 : 0;
        track.weight = track.from + (target - track.from) * eased;
      }
    }
    _apply();
    if (_fade == 1) _tracks.removeWhere((_Track track) => !identical(track, _current));

    if (!_current.loop && _current.time >= _rig.durationOf(current)) {
      _finish();
    } else if (current == ZettiAnimation.idle) {
      _idle(dt);
    }
  }

  void _queue(ZettiAnimation animation, bool loop) {
    _queued = animation;
    _queuedLoop = loop;
  }

  void _finish() {
    final ZettiAnimation? queued = _queued;
    final ZettiAnimation? next = current.continuation;
    _queued = null;
    if (next != null) {
      _start(next, next.loop, seamless: true);
      if (queued != null) _queue(queued, _queuedLoop);
    } else if (queued != null) {
      _start(queued, _queuedLoop, seamless: queued == current);
    } else {
      _start(ZettiAnimation.idle, true);
    }
  }

  void _idle(double dt) {
    _quiet += dt;
    final Duration? limit = sleepAfter;
    if (limit != null && _quiet * 1000 >= limit.inMilliseconds) {
      _quiet = 0;
      _start(ZettiAnimation.sleep, false);
      return;
    }
    if (!ambient) return;
    _untilAmbient -= dt;
    if (_untilAmbient > 0) return;
    _scheduleAmbient();
    const List<ZettiAnimation> glances = <ZettiAnimation>[
      ZettiAnimation.lookAround,
      ZettiAnimation.blink,
      ZettiAnimation.lookAround,
    ];
    _start(glances[_random.nextInt(glances.length)], false);
  }

  void _scheduleAmbient() => _untilAmbient = 5 + _random.nextDouble() * 6;

  void _start(ZettiAnimation animation, bool loop, {bool seamless = false}) {
    if (animation == current && _current.loop && loop) return;
    _Track? next;
    for (final _Track track in _tracks) {
      if (track.animation == animation) next = track;
    }
    if (next == null) {
      next = _Track(animation, loop);
      _tracks.add(next);
    } else if (identical(next, _current) || !loop && next.weight < 0.05) {
      next.time = 0;
    }
    // A clip caught while still fading out carries on from where it is.
    next.loop = loop;
    _current = next;
    if (seamless) {
      for (final _Track track in _tracks) {
        track.weight = identical(track, next) ? 1 : 0;
      }
      _fade = 1;
      _apply();
      _tracks.removeWhere((_Track track) => !identical(track, next));
      return;
    }
    for (final _Track track in _tracks) {
      track.from = track.weight;
    }
    _fade = 0;
  }

  void _apply() {
    for (final _Track track in _tracks) {
      _rig.pose(track.animation, track.time, track.weight);
    }
  }
}
