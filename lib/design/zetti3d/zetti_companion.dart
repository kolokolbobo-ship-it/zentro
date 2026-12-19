import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'zetti_3d_view.dart';
import 'zetti_animation.dart';
import 'zetti_animator.dart';

/// Zetti living freely inside the parent's bounds: tap him, stroke him with a
/// long press, pick him up, throw him around. Fills its parent, but only Zetti
/// himself takes touches.
class ZettiCompanion extends StatefulWidget {
  const ZettiCompanion({
    super.key,
    this.size = 160,
    this.onReady,
    this.sleepAfter = const Duration(seconds: 45),
  });

  final double size;

  /// Hands out the animator so the app can trigger reactions by name.
  final ValueChanged<ZettiAnimator>? onReady;
  final Duration sleepAfter;

  @override
  State<ZettiCompanion> createState() => _ZettiCompanionState();
}

class _ZettiCompanionState extends State<ZettiCompanion> {
  static const double _gravity = 2600;

  final ValueNotifier<int> _moved = ValueNotifier<int>(0);
  ZettiAnimator? _animator;
  Size _area = Size.zero;
  Offset? _position;
  Offset _velocity = Offset.zero;
  double _tilt = 0;
  bool _held = false;
  bool _airborne = false;

  double get _floor => math.max(0, _area.height - widget.size);
  double get _right => math.max(0, _area.width - widget.size);

  @override
  void dispose() {
    _moved.dispose();
    super.dispose();
  }

  void _grab(DragStartDetails _) {
    _held = true;
    _airborne = false;
    _velocity = Offset.zero;
    _animator?.play(ZettiAnimation.dragReaction, force: true);
  }

  void _drag(DragUpdateDetails details) {
    final Offset wanted = _position! + details.delta;
    _position = Offset(wanted.dx.clamp(0, _right), wanted.dy.clamp(0, _floor));
    _velocity = Offset.lerp(_velocity, details.delta * 60, 0.3)!;
    _moved.value++;
  }

  void _release([DragEndDetails? details]) {
    if (!_held) return;
    _held = false;
    _airborne = true;
    final Offset speed = details?.velocity.pixelsPerSecond ?? Offset.zero;
    _velocity = Offset(speed.dx.clamp(-1600, 1600), speed.dy.clamp(-1600, 1600));
  }

  void _tick(double seconds) {
    final double dt = math.min(seconds, 0.05);
    final Offset? at = _position;
    if (at == null) return;
    if (_held) _velocity *= math.exp(-8 * dt);
    if (_airborne) _fly(at, dt);
    final double lean = _held || _airborne ? (_velocity.dx / 2200).clamp(-0.45, 0.45) : 0;
    final double tilt = _tilt + (lean - _tilt) * (1 - math.exp(-10 * dt));
    if (_airborne || (tilt - _tilt).abs() > 0.0005) {
      _tilt = tilt;
      _moved.value++;
    }
  }

  void _fly(Offset from, double dt) {
    _velocity = Offset(_velocity.dx, _velocity.dy + _gravity * dt);
    final Offset to = from + _velocity * dt;
    double x = to.dx;
    if (x < 0 || x > _right) {
      _animator?.play(x < 0 ? ZettiAnimation.edgeReactionLeft : ZettiAnimation.edgeReaction, force: true);
      x = x.clamp(0, _right);
      _velocity = Offset(-_velocity.dx * 0.35, _velocity.dy);
    }
    if (to.dy < _floor) {
      _position = Offset(x, math.max(0, to.dy));
      return;
    }
    _position = Offset(x, _floor);
    _airborne = false;
    final double landing = _velocity.distance;
    _velocity = Offset.zero;
    if (landing > 1500) {
      _animator?.play(ZettiAnimation.fall, force: true);
    } else if (landing > 250) {
      _animator?.play(ZettiAnimation.impact, force: true);
    } else {
      _animator?.rest();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _area = constraints.biggest;
        final Offset at = _position ?? Offset(_right, _floor);
        // A resized parent must not leave him outside or hanging in the air.
        _position = _held || _airborne
            ? Offset(at.dx.clamp(0, _right), at.dy.clamp(0, _floor))
            : Offset(at.dx.clamp(0, _right), _floor);
        return ValueListenableBuilder<int>(
          valueListenable: _moved,
          builder: (BuildContext context, int _, Widget? child) => Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned(
                left: _position!.dx,
                top: _position!.dy,
                child: Transform.rotate(angle: _tilt, alignment: Alignment.topCenter, child: child),
              ),
            ],
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _animator?.play(ZettiAnimation.tapReaction),
            onLongPress: () => _animator?.play(ZettiAnimation.petReaction),
            onPanStart: _grab,
            onPanUpdate: _drag,
            onPanEnd: _release,
            onPanCancel: _release,
            child: Zetti3dStage(
              size: widget.size,
              fallback: const SizedBox.shrink(),
              sleepAfter: widget.sleepAfter,
              onTick: _tick,
              onReady: (ZettiAnimator animator) {
                _animator = animator;
                widget.onReady?.call(animator);
              },
            ),
          ),
        );
      },
    );
  }
}
