import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';

import '../zetti_mascot.dart';
import 'zetti_animation.dart';
import 'zetti_animator.dart';
import 'zetti_scene.dart';

/// Draws the 3D Zetti in a [size] x [size] box with his feet where the 2D
/// mascot has them. Shows [fallback] whenever the model cannot be borrowed.
class Zetti3dStage extends StatefulWidget {
  const Zetti3dStage({
    super.key,
    required this.size,
    required this.fallback,
    this.onReady,
    this.onTick,
    this.ambient = true,
    this.sleepAfter,
  });

  final double size;
  final Widget fallback;

  /// Receives the animator once, before the first frame.
  final ValueChanged<ZettiAnimator>? onReady;
  final ValueChanged<double>? onTick;
  final bool ambient;
  final Duration? sleepAfter;

  /// Jumps, waving arms and the ball need air around the mascot's box.
  static const double overscan = 1.5;

  @override
  State<Zetti3dStage> createState() => _Zetti3dStageState();
}

class _Zetti3dStageState extends State<Zetti3dStage> {
  ZettiScene? _zetti;
  ZettiAnimator? _animator;

  @override
  void initState() {
    super.initState();
    final ZettiScene? zetti = _zetti = ZettiScene.borrow();
    if (zetti == null) return;
    zetti.reset();
    final ZettiAnimator animator = _animator = ZettiAnimator(
      zetti,
      ambient: widget.ambient,
      sleepAfter: widget.sleepAfter,
    );
    widget.onReady?.call(animator);
  }

  @override
  void dispose() {
    if (_zetti != null) ZettiScene.giveBack();
    super.dispose();
  }

  void _tick(Duration _, double seconds) {
    _animator!.advance(seconds);
    _zetti!.syncGlow();
    widget.onTick?.call(seconds);
  }

  @override
  Widget build(BuildContext context) {
    final ZettiScene? zetti = _zetti;
    if (zetti == null) return widget.fallback;
    final double stage = widget.size * Zetti3dStage.overscan;
    return SizedBox.square(
      dimension: widget.size,
      child: OverflowBox(
        alignment: Alignment.bottomCenter,
        maxWidth: stage,
        maxHeight: stage,
        child: SceneView(
          zetti.scene,
          camera: ZettiScene.camera,
          onTick: _tick,
          maxFrameRate: 60,
        ),
      ),
    );
  }
}

/// 3D counterpart of [ZettiMascot]: the same modes, played by the rigged model.
class Zetti3dView extends StatefulWidget {
  const Zetti3dView({super.key, required this.mode, required this.size, required this.fallback});

  final ZettiMode mode;
  final double size;
  final Widget fallback;

  static ZettiAnimation animationFor(ZettiMode mode) => switch (mode) {
    ZettiMode.idle => ZettiAnimation.idle,
    ZettiMode.dance => ZettiAnimation.dance,
    ZettiMode.football => ZettiAnimation.football,
    ZettiMode.excited => ZettiAnimation.excited,
    ZettiMode.sad => ZettiAnimation.sad,
    ZettiMode.angry => ZettiAnimation.angry,
  };

  /// Length of the looping clip and the moments a foot meets the ball or the
  /// floor, for sound effects.
  static ({Duration period, List<Duration> hits})? hitsFor(ZettiMode mode) => switch (mode) {
    ZettiMode.football => (
      period: const Duration(seconds: 4),
      hits: const <Duration>[Duration(milliseconds: 950), Duration(milliseconds: 1950)],
    ),
    ZettiMode.angry => (
      period: const Duration(milliseconds: 2400),
      hits: const <Duration>[Duration(milliseconds: 870), Duration(milliseconds: 1490)],
    ),
    _ => null,
  };

  @override
  State<Zetti3dView> createState() => _Zetti3dViewState();
}

class _Zetti3dViewState extends State<Zetti3dView> {
  ZettiAnimator? _animator;

  void _play() => _animator?.play(Zetti3dView.animationFor(widget.mode), loop: true, force: true);

  @override
  void didUpdateWidget(Zetti3dView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) _play();
  }

  @override
  Widget build(BuildContext context) => Zetti3dStage(
    size: widget.size,
    fallback: widget.fallback,
    onReady: (ZettiAnimator animator) {
      _animator = animator;
      _play();
    },
  );
}
