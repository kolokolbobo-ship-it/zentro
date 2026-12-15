import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/widgets.dart';

import '../../design/zetti_mascot.dart';
import '../../playback/playback_models.dart';
import '../../playback/player_controller.dart';
import '../../playback/zetti_sounds.dart';

/// Zetti loading overlay: shows while the controller is loading a (new)
/// video, cycles idle/dance/football entertainment, plays a short
/// celebration the moment the new video is actually ready (first frame,
/// signalled by the snapshot leaving `loading`), and shows a brief sad
/// reaction before the normal error UI when loading fails.
///
/// Sounds stop on ready/error/hide/dispose; the dance tune never overlaps
/// the video because it is stopped before the excited jingle plays.
class ZettiLoadingOverlay extends StatefulWidget {
  const ZettiLoadingOverlay({super.key, required this.snapshot, required this.soundEnabled});

  final PlaybackSnapshot snapshot;
  final bool soundEnabled;

  @override
  State<ZettiLoadingOverlay> createState() => _ZettiLoadingOverlayState();
}

class _ZettiLoadingOverlayState extends State<ZettiLoadingOverlay> {
  final math.Random _random = math.Random();

  ZettiMode _mode = ZettiMode.idle;
  ZettiSeason _season = zettiSeasonForDate(DateTime.now());
  bool _visible = false;
  bool _finished = false;
  double _opacity = 0;
  bool _reducedMotion = false;
  DateTime _waitingSince = DateTime.now();

  Timer? _rotationTimer;
  Timer? _kickTimer;
  Timer? _kickPeriodic;
  Timer? _landTimer;
  Timer? _hideTimer;
  Timer? _removeTimer;
  Timer? _seasonTimer;

  bool get _loading => widget.snapshot.status == PlaybackStatus.loading;
  Duration get _waiting => DateTime.now().difference(_waitingSince);

  @override
  void initState() {
    super.initState();
    unawaited(ZettiSounds.instance.setEnabled(widget.soundEnabled));
    _seasonTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final ZettiSeason next = zettiSeasonForDate(DateTime.now());
      if (next != _season && mounted) setState(() => _season = next);
    });
    if (_loading) _startCycle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(ZettiLoadingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.soundEnabled != widget.soundEnabled) {
      unawaited(ZettiSounds.instance.setEnabled(widget.soundEnabled));
      if (widget.soundEnabled && _visible && !_finished && _mode == ZettiMode.dance) {
        unawaited(ZettiSounds.instance.startDanceMusic());
      }
    }
    if (_loading && !_visible) {
      _startCycle();
    } else if (_loading && _finished) {
      // A new load started during the excited/sad tail: restart cleanly.
      _hideTimer?.cancel();
      _removeTimer?.cancel();
      _finished = false;
      _startCycle();
    } else if (!_loading && _visible && !_finished) {
      _finishCycle(error: widget.snapshot.hasError);
    }
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    _kickTimer?.cancel();
    _kickPeriodic?.cancel();
    _landTimer?.cancel();
    _hideTimer?.cancel();
    _removeTimer?.cancel();
    _seasonTimer?.cancel();
    unawaited(ZettiSounds.instance.stopAll());
    super.dispose();
  }

  void _startCycle() {
    _waitingSince = DateTime.now();
    _visible = true;
    _opacity = 1;
    _finished = false;
    _mode = _pickMode(excluding: null);
    _applyModeSideEffects();
    _scheduleRotation();
    if (mounted) setState(() {});
  }

  void _finishCycle({required bool error}) {
    _finished = true;
    _rotationTimer?.cancel();
    _kickTimer?.cancel();
    _kickPeriodic?.cancel();
    _landTimer?.cancel();
    unawaited(ZettiSounds.instance.stopMusic());
    if (error) {
      _mode = ZettiMode.sad;
      unawaited(ZettiSounds.instance.playSad());
      _hideTimer = Timer(const Duration(milliseconds: 950), _hide);
    } else {
      _mode = ZettiMode.excited;
      unawaited(ZettiSounds.instance.playSuccess());
      _hideTimer = Timer(Duration(milliseconds: _reducedMotion ? 250 : 700), _hide);
    }
    if (mounted) setState(() {});
  }

  void _hide() {
    if (!mounted) return;
    setState(() => _opacity = 0);
    _removeTimer = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      setState(() {
        _visible = false;
        _finished = false;
      });
    });
  }

  ZettiMode _pickMode({required ZettiMode? excluding}) {
    if (_reducedMotion) return ZettiMode.idle;
    const List<ZettiMode> pool = <ZettiMode>[
      ZettiMode.idle,
      ZettiMode.dance,
      ZettiMode.football,
      ZettiMode.dance,
      ZettiMode.idle,
    ];
    ZettiMode next = pool[_random.nextInt(pool.length)];
    if (next == excluding) {
      next = pool[(_random.nextInt(pool.length) + 1) % pool.length];
    }
    return next;
  }

  void _applyModeSideEffects() {
    _kickTimer?.cancel();
    _kickPeriodic?.cancel();
    _landTimer?.cancel();
    switch (_mode) {
      case ZettiMode.dance:
        unawaited(ZettiSounds.instance.startDanceMusic());
        unawaited(ZettiSounds.instance.playJump());
        break;
      case ZettiMode.football:
        unawaited(ZettiSounds.instance.stopMusic());
        _scheduleFootballKicks();
        break;
      case ZettiMode.idle:
      case ZettiMode.excited:
      case ZettiMode.sad:
        unawaited(ZettiSounds.instance.stopMusic());
        break;
    }
  }

  void _scheduleFootballKicks() {
    // Mascot football cycle is 4 s; the kick lands ~1.2 s into each cycle.
    _kickTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!_visible || _finished || _mode != ZettiMode.football) return;
      unawaited(ZettiSounds.instance.playKick());
      _landTimer = Timer(const Duration(milliseconds: 900), () {
        if (_visible && !_finished && _mode == ZettiMode.football) {
          unawaited(ZettiSounds.instance.playLand());
        }
      });
      _kickPeriodic = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!_visible || _finished || _mode != ZettiMode.football) return;
        unawaited(ZettiSounds.instance.playKick());
        _landTimer?.cancel();
        _landTimer = Timer(const Duration(milliseconds: 900), () {
          if (_visible && !_finished && _mode == ZettiMode.football) {
            unawaited(ZettiSounds.instance.playLand());
          }
        });
      });
    });
  }

  void _scheduleRotation() {
    _rotationTimer?.cancel();
    if (_reducedMotion) return;
    final int ms = 6000 + _random.nextInt(4000);
    _rotationTimer = Timer(Duration(milliseconds: ms), () {
      if (!mounted || !_visible || _finished || !_loading) return;
      setState(() => _mode = _pickMode(excluding: _mode));
      _applyModeSideEffects();
      _scheduleRotation();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double size = (math.min(constraints.maxWidth * 0.44, constraints.maxHeight * 0.52))
              .clamp(120.0, 230.0);
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 92),
              child: AnimatedOpacity(
                opacity: _opacity,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                child: ZettiMascot(
                  mode: _mode,
                  season: _season,
                  size: size,
                  reducedMotion: _reducedMotion,
                  waiting: _waiting,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
