import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../design/zetti3d/zetti_3d_view.dart';
import '../../design/zetti3d/zetti_scene.dart';
import '../../design/zetti_mascot.dart';
import '../../playback/playback_models.dart';
import '../../playback/player_controller.dart';
import '../../playback/zetti_sounds.dart';

/// Zetti loading overlay: shows while the controller is loading a (new)
/// video, cycles idle/dance/football entertainment, plays a short visual
/// celebration the moment the new video is actually ready (first frame,
/// signalled by the snapshot leaving `loading`), and shows a brief sad
/// reaction before the normal error UI when loading fails.
///
/// All sounds stop before the first frame is presented, so the mascot never
/// talks over the video. The overlay is disposed with the player, which also
/// stops and releases both audio players.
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
  bool _precached = false;

  /// Decided once per load, so Zetti never changes looks in front of the user.
  /// The 3D model wears the beanie; cap season stays 2D.
  bool _use3d = false;

  Timer? _rotationTimer;
  Timer? _kickTimer;
  Timer? _kickPeriodic;
  Timer? _hideTimer;
  Timer? _removeTimer;
  Timer? _angryTimer;
  Timer? _punchTimer;
  Timer? _firstPunchTimer;
  Timer? _seasonTimer;
  int _punchCount = 0;

  bool get _loading => widget.snapshot.status == PlaybackStatus.loading;

  @override
  void initState() {
    super.initState();
    unawaited(ZettiSounds.instance.setEnabled(widget.soundEnabled));
    _seasonTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final ZettiSeason next = zettiSeasonForDate(DateTime.now());
      if (next != _season && mounted) setState(() => _season = next);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (!_precached) {
      _precached = true;
      // Decode the seasonal render ahead of the first loading frame so the
      // mascot is visible immediately instead of popping in after ~1 s.
      precacheImage(
        AssetImage(_season == ZettiSeason.cap ? zettiCapAsset : zettiBeanieAsset),
        context,
      ).catchError((Object _) {});
    }
    if (_reducedMotion && _visible && !_finished && _mode != ZettiMode.idle) {
      setState(() => _mode = ZettiMode.idle);
      _applyModeSideEffects();
    }
    if (_loading && !_visible) _startCycle();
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
    _hideTimer?.cancel();
    _removeTimer?.cancel();
    _angryTimer?.cancel();
    _punchTimer?.cancel();
    _firstPunchTimer?.cancel();
    _seasonTimer?.cancel();
    unawaited(ZettiSounds.instance.stopAll());
    super.dispose();
  }

  void _startCycle() {
    _angryTimer?.cancel();
    _punchTimer?.cancel();
    _firstPunchTimer?.cancel();
    _hideTimer?.cancel();
    _removeTimer?.cancel();
    _visible = true;
    _opacity = 1;
    _finished = false;
    _use3d = _use3d || _season == ZettiSeason.beanie && !_reducedMotion && ZettiScene.available;
    _mode = _pickMode(excluding: null);
    _applyModeSideEffects();
    _scheduleRotation();
    // A genuinely long load makes Zetti lose patience with the wall.
    _angryTimer = Timer(const Duration(seconds: 12), _goAngry);
    if (mounted) setState(() {});
  }

  void _goAngry() {
    if (!mounted || !_visible || _finished || !_loading) return;
    _rotationTimer?.cancel();
    setState(() => _mode = ZettiMode.angry);
    unawaited(ZettiSounds.instance.stopMusic());
    unawaited(ZettiSounds.instance.playJump());
    _punchCount = 0;
    void punch() {
      if (!mounted || !_visible || _finished || _mode != ZettiMode.angry) return;
      _punchCount++;
      unawaited(_punchCount % 3 == 0
          ? ZettiSounds.instance.playCrack()
          : ZettiSounds.instance.playPunch());
    }

    if (_use3d) {
      _scheduleHits(ZettiMode.angry, punch);
      return;
    }
    _punchTimer = Timer.periodic(const Duration(milliseconds: 900), (_) => punch());
    _firstPunchTimer = Timer(const Duration(milliseconds: 400), punch);
  }

  void _finishCycle({required bool error}) {
    _finished = true;
    _angryTimer?.cancel();
    _punchTimer?.cancel();
    _firstPunchTimer?.cancel();
    _rotationTimer?.cancel();
    _kickTimer?.cancel();
    _kickPeriodic?.cancel();
    // First frame is about to be visible: silence everything immediately.
    unawaited(ZettiSounds.instance.stopAll());
    if (error) {
      _mode = ZettiMode.sad;
      unawaited(ZettiSounds.instance.playSad());
      _hideTimer = Timer(const Duration(milliseconds: 950), _hide);
    } else {
      // Visual celebration only: the video's own audio owns the speakers now.
      _mode = ZettiMode.excited;
      _hideTimer = Timer(Duration(milliseconds: _reducedMotion ? 250 : 700), _hide);
    }
    if (mounted) setState(() {});
  }

  void _hide() {
    if (!mounted) return;
    unawaited(ZettiSounds.instance.stopAll());
    setState(() => _opacity = 0);
    _removeTimer = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      setState(() {
        _visible = false;
        _finished = false;
        _use3d = false;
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
    final List<ZettiMode> options =
        pool.where((ZettiMode mode) => mode != excluding).toList(growable: false);
    return options[_random.nextInt(options.length)];
  }

  void _applyModeSideEffects() {
    _kickTimer?.cancel();
    _kickPeriodic?.cancel();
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
      case ZettiMode.angry:
        unawaited(ZettiSounds.instance.stopMusic());
        break;
    }
  }

  void _scheduleFootballKicks() {
    // The juggle cycle is 2 s: the ring leaves the foot at the start of each
    // bounce, so a soft kick lands just after every cycle boundary.
    void kick() {
      if (!_visible || _finished || _mode != ZettiMode.football) return;
      unawaited(ZettiSounds.instance.playKick());
    }

    if (_use3d) {
      _scheduleHits(ZettiMode.football, kick);
      return;
    }
    _kickTimer = Timer(const Duration(milliseconds: 180), () {
      kick();
      _kickPeriodic = Timer.periodic(const Duration(seconds: 2), (_) => kick());
    });
  }

  /// Keeps a sound on the frames where the 3D clip makes contact.
  void _scheduleHits(ZettiMode mode, VoidCallback hit) {
    _kickTimer?.cancel();
    final ({Duration period, List<Duration> hits}) clip = Zetti3dView.hitsFor(mode)!;
    int count = 0;
    void next() {
      final Duration at = clip.period * (count ~/ clip.hits.length) + clip.hits[count % clip.hits.length];
      count++;
      final Duration previous = count == 1
          ? Duration.zero
          : clip.period * ((count - 2) ~/ clip.hits.length) + clip.hits[(count - 2) % clip.hits.length];
      _kickTimer = Timer(at - previous, () {
        hit();
        next();
      });
    }

    next();
  }

  void _scheduleRotation() {
    _rotationTimer?.cancel();
    if (_reducedMotion) return;
    final int ms = 6000 + _random.nextInt(4000);
    _rotationTimer = Timer(Duration(milliseconds: ms), () {
      if (!mounted || !_visible || _finished || !_loading) return;
      if (_mode == ZettiMode.angry) return; // anger runs until the video lands
      setState(() => _mode = _pickMode(excluding: _mode));
      _applyModeSideEffects();
      _scheduleRotation();
    });
  }

  Widget _mascot(double size) {
    final Widget flat = ZettiMascot(
      mode: _mode,
      season: _season,
      size: size,
      reducedMotion: _reducedMotion,
    );
    return _use3d && !_reducedMotion ? Zetti3dView(mode: _mode, size: size, fallback: flat) : flat;
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double h = constraints.maxHeight;
          final double size = math
              .min(math.min(constraints.maxWidth * 0.5, h * 0.7), 240.0)
              .clamp(72.0, 240.0)
              .toDouble();
          final double bottom = (h * 0.12).clamp(6.0, 56.0).toDouble();
          final bool angry = _mode == ZettiMode.angry;
          return AnimatedAlign(
            alignment: angry ? Alignment.bottomRight : Alignment.bottomCenter,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: AnimatedOpacity(
                opacity: _opacity,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                child: _mascot(size),
              ),
            ),
          );
        },
      ),
    );
  }
}
