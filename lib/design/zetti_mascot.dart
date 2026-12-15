import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Zetti — Zentro's mascot. A small black robot with a glowing cyan visor,
/// rendered from high-resolution 3D seasonal assets and animated with smooth
/// transform wrappers.
///
/// He wears a Zentro cap from March to August and a warm beanie (with
/// pompom) from September to February, picked from the device's local date.
enum ZettiMode { idle, dance, football, excited, sad }

enum ZettiSeason { cap, beanie }

/// Seasonal hat for [date]: cap in spring/summer, beanie in autumn/winter.
ZettiSeason zettiSeasonForDate(DateTime date) =>
    (date.month >= 3 && date.month <= 8) ? ZettiSeason.cap : ZettiSeason.beanie;

String _assetForSeason(ZettiSeason season) => season == ZettiSeason.cap
    ? 'assets/branding/zetti-cap.png'
    : 'assets/branding/zetti-beanie.png';

class ZettiMascot extends StatefulWidget {
  const ZettiMascot({
    super.key,
    required this.mode,
    this.season,
    this.size = 180,
    this.reducedMotion = false,
    this.waiting = Duration.zero,
  });

  final ZettiMode mode;
  final ZettiSeason? season;

  /// Logical design size (scales the mascot cleanly inside [size] x [size]).
  final double size;
  final bool reducedMotion;

  /// How long the user has been waiting; long waits make Zetti impatient.
  final Duration waiting;

  @override
  State<ZettiMascot> createState() => _ZettiMascotState();
}

class _ZettiMascotState extends State<ZettiMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _cycles = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    _controller.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed) _cycles++;
    });
    if (!widget.reducedMotion) _controller.repeat();
  }

  @override
  void didUpdateWidget(ZettiMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reducedMotion && !oldWidget.reducedMotion) {
      _controller.stop();
    } else if (!widget.reducedMotion && oldWidget.reducedMotion) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ZettiSeason season =
        widget.season ?? zettiSeasonForDate(DateTime.now());
    final Widget mascotImage = Image.asset(
      _assetForSeason(season),
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Zetti',
    );

    if (widget.reducedMotion) {
      return SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: Opacity(
            opacity: widget.mode == ZettiMode.sad ? 0.85 : 1.0,
            child: mascotImage,
          ),
        ),
      );
    }

    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? child) {
            final double t = _cycles * 16.0 + _controller.value * 16.0;
            final Duration totalWait =
                widget.waiting + Duration(milliseconds: (t * 1000).round());
            final _MotionPose pose = _poseFor(widget.mode, t, totalWait);
            final double unit = widget.size / 180.0;

            Widget figure = Transform.translate(
              offset: Offset(pose.shiftX * unit, pose.bounceY * unit),
              child: Transform.rotate(
                angle: pose.tilt,
                alignment: Alignment.bottomCenter,
                child: Transform.scale(
                  scaleX: pose.scaleX,
                  scaleY: pose.scaleY,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              ),
            );

            if (widget.mode == ZettiMode.sad) {
              figure = Opacity(opacity: 0.85, child: figure);
            }

            if (widget.mode != ZettiMode.football) {
              return figure;
            }

            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: <Widget>[
                figure,
                _FootballWidget(
                  size: widget.size,
                  phase: pose.ballPhase,
                ),
              ],
            );
          },
          child: mascotImage,
        ),
      ),
    );
  }
}

class _MotionPose {
  const _MotionPose({
    this.bounceY = 0,
    this.shiftX = 0,
    this.tilt = 0,
    this.scaleX = 1,
    this.scaleY = 1,
    this.ballPhase = 0,
  });

  final double bounceY;
  final double shiftX;
  final double tilt;
  final double scaleX;
  final double scaleY;
  final double ballPhase;
}

_MotionPose _poseFor(ZettiMode mode, double t, Duration wait) {
  final double impatience = (wait.inSeconds / 12).clamp(0.0, 1.0);
  switch (mode) {
    case ZettiMode.dance:
      final double beat = t * 2 * math.pi * 1.5;
      final double hop = math.sin(beat).abs();
      return _MotionPose(
        bounceY: -hop * 8.0,
        shiftX: math.sin(t * 2 * math.pi * 0.75) * 4.0,
        tilt: math.sin(t * 2 * math.pi * 0.75 + 0.5) * 0.08,
        scaleX: 1.0 + (1.0 - hop) * 0.025,
        scaleY: 1.0 - (1.0 - hop) * 0.025,
      );
    case ZettiMode.football:
      final double p = (t % 4) / 4;
      final bool celebrating = p > 0.6 && p < 0.88;
      final bool kicking = p >= 0.24 && p <= 0.44;
      final double kickPulse =
          kicking ? math.sin(((p - 0.24) / 0.20) * math.pi) : 0.0;
      return _MotionPose(
        bounceY: celebrating
            ? -math.sin((p - 0.6) / 0.28 * math.pi) * 9.0
            : -math.sin(t * 2 * math.pi * 0.5).abs() * 1.5,
        shiftX: kickPulse * 4.0,
        tilt: celebrating
            ? math.sin(t * 6) * 0.06
            : -0.03 - kickPulse * 0.08,
        ballPhase: p,
      );
    case ZettiMode.excited:
      final double jump = math.sin(t * 2 * math.pi * 2.2).abs();
      return _MotionPose(
        bounceY: -jump * 10.0,
        shiftX: math.sin(t * 2 * math.pi * 1.1) * 2.5,
        tilt: math.sin(t * 2 * math.pi * 1.1) * 0.07,
        scaleX: 1.0 + (1.0 - jump) * 0.035,
        scaleY: 1.0 - (1.0 - jump) * 0.035,
      );
    case ZettiMode.sad:
      return _MotionPose(
        bounceY: 4.0 + math.sin(t * 2 * math.pi * 0.35) * 1.0,
        tilt: 0.08,
        scaleX: 1.01,
        scaleY: 0.97,
      );
    case ZettiMode.idle:
      final double breathe = math.sin(t * 2 * math.pi * 0.5);
      final double impatientHop =
          impatience * math.sin(t * 2 * math.pi * 2.5).abs() * 2.5;
      return _MotionPose(
        bounceY: breathe * 2.0 - impatientHop,
        tilt: math.sin(t * 2 * math.pi * 0.2) * (0.035 + impatience * 0.03),
      );
  }
}

class _FootballWidget extends StatelessWidget {
  const _FootballWidget({
    required this.size,
    required this.phase,
  });

  final double size;
  final double phase;

  @override
  Widget build(BuildContext context) {
    final double ballDiameter = (size * 0.125).clamp(12.0, 32.0);
    double normX;
    double normY = 0;
    if (phase < 0.3) {
      normX = 0.78 - (phase / 0.3) * 0.20;
    } else if (phase < 0.62) {
      final double q = (phase - 0.3) / 0.32;
      normX = 0.58 + q * 0.24;
      normY = -math.sin(q * math.pi) * 0.22;
    } else if (phase < 0.88) {
      final double q = (phase - 0.62) / 0.26;
      normX = 0.82 - q * 0.12;
      normY = -math.sin(q * math.pi * 2).abs() * 0.05;
    } else {
      normX = 0.70 + ((phase - 0.88) / 0.12) * 0.08;
    }

    final double dx = (normX - 0.5) * size;
    final double dy = (0.37 + normY) * size;
    final double rotation = dx / (ballDiameter * 0.5);

    return Transform.translate(
      offset: Offset(dx, dy),
      child: Transform.rotate(
        angle: rotation,
        child: SizedBox.square(
          dimension: ballDiameter,
          child: CustomPaint(painter: _FootballPainter()),
        ),
      ),
    );
  }
}

class _FootballPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double r = size.width / 2;

    canvas.drawCircle(
      center,
      r,
      Paint()..color = const Color(0xFFF2F3F7),
    );

    final Paint seam = Paint()
      ..color = const Color(0xFF23242E)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, r * 0.28, seam);
    for (int i = 0; i < 4; i++) {
      final double angle = i * (math.pi / 2);
      canvas.drawCircle(
        center + Offset(math.cos(angle) * r * 0.64, math.sin(angle) * r * 0.64),
        r * 0.22,
        seam,
      );
    }

    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = const Color(0xFF23242E).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_FootballPainter oldDelegate) => false;
}
