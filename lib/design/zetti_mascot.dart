import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Zetti — Zentro's mascot: a small black robot with a glowing cyan visor.
/// The base renders are bundled 3D images (`assets/branding/zetti-cap.png`
/// for spring/summer, `zetti-beanie.png` for autumn/winter); all life —
/// hover/flight, dance, football juggling, blinking/winking, facial mimicry
/// and anger at the wall — is layered on top with transforms and small
/// painters, so the character's proportions never change between states.
enum ZettiMode { idle, dance, football, excited, sad, angry }

enum ZettiSeason { cap, beanie }

/// Seasonal hat for [date]: cap in spring/summer, beanie in autumn/winter.
ZettiSeason zettiSeasonForDate(DateTime date) =>
    (date.month >= 3 && date.month <= 8) ? ZettiSeason.cap : ZettiSeason.beanie;

const String zettiCapAsset = 'assets/branding/zetti-cap-body.png';
const String zettiBeanieAsset = 'assets/branding/zetti-beanie-body.png';
const String zettiHandLeftAsset = 'assets/branding/zetti-hand-left.png';
const String zettiHandRightAsset = 'assets/branding/zetti-hand-right.png';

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

  /// Logical design size (the image is drawn to fit [size] x [size]).
  final double size;
  final bool reducedMotion;

  /// Extra waiting time added to the mascot's own monotonic clock. Normally
  /// left at zero: the mascot starts counting when it is created, which is
  /// exactly when the load starts.
  final Duration waiting;

  @override
  State<ZettiMascot> createState() => _ZettiMascotState();
}

class _ZettiMascotState extends State<ZettiMascot> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _clock = ValueNotifier<double>(0);
  bool _assetReady = false;
  bool _handsWarmed = false;
  String? _asset;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    // A monotonic clock (not a repeating 16 s controller) so the periodic
    // idle/dance phases never jump when the controller loops.
    _ticker = createTicker((Duration elapsed) {
      _clock.value = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    });
    if (!widget.reducedMotion) _ticker.start();
  }

  Widget _hand({required bool left, required double time}) {
    return Transform.rotate(
      angle: _handAngle(widget.mode, time, left: left),
      alignment: Alignment(left ? -0.305 : 0.305, 0.543),
      child: Image.asset(
        left ? zettiHandLeftAsset : zettiHandRightAsset,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            const SizedBox.shrink(),
      ),
    );
  }

  /// Wrist angle for the rendered hand sprites. Positive swings the left
  /// hand outward (away from the body); the right hand mirrors it. The
  /// pivot alignment above matches the wrist ball at (356, 790) / (668, 790)
  /// in the 1024 px renders.
  static double _handAngle(ZettiMode mode, double time, {required bool left}) {
    final double dir = left ? 1 : -1;
    switch (mode) {
      case ZettiMode.idle:
        final double flightPhase = time % 12;
        final bool flying = flightPhase > 7.4 && flightPhase < 10.6;
        final double winkPhase = (time % 6.2) / 6.2;
        final bool winking = !left && winkPhase > 0.7 && winkPhase < 0.86;
        if (flying) {
          return dir * (0.2 + 0.16 * math.sin(time * 2 * math.pi * 3.4));
        }
        if (winking) {
          return -0.36 + 0.12 * math.sin(time * 2 * math.pi * 6);
        }
        return dir * 0.04 * math.sin(time * 2 * math.pi * 0.42);
      case ZettiMode.dance:
        final double beat = time * 2 * math.pi * 1.6;
        return dir * (0.1 + 0.28 * math.sin(beat));
      case ZettiMode.excited:
        return dir * (0.2 + 0.18 * math.sin(time * 2 * math.pi * 4.2));
      case ZettiMode.football:
        return dir * 0.05 * math.sin(time * 2 * math.pi);
      case ZettiMode.sad:
        return dir * 0.02;
      case ZettiMode.angry:
        return left ? 0.16 * math.sin(time * 2 * math.pi * 5) : 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveAsset();
  }

  @override
  void didUpdateWidget(ZettiMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reducedMotion != oldWidget.reducedMotion) {
      if (widget.reducedMotion) {
        _ticker.stop();
        _clock.value = 0;
      } else {
        _ticker.start();
      }
    }
    if (widget.season != oldWidget.season) _resolveAsset();
  }

  /// Resolves the seasonal render up front so the face/arm overlays are only
  /// painted once the image actually has pixels. Without this, a slow decode
  /// shows stray brows and lids floating in the middle of the player.
  void _resolveAsset() {
    final String next =
        (widget.season ?? zettiSeasonForDate(DateTime.now())) == ZettiSeason.cap
            ? zettiCapAsset
            : zettiBeanieAsset;
    if (next == _asset) return;
    _asset = next;
    _assetReady = false;
    if (_listener != null) _stream?.removeListener(_listener!);
    final ImageStream stream = AssetImage(next).resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        if (synchronousCall) {
          _assetReady = true;
        } else if (mounted && !_assetReady) {
          setState(() => _assetReady = true);
        }
      },
      onError: (Object error, StackTrace? stackTrace) {},
    );
    stream.addListener(_listener!);
    _stream = stream;
    if (!_handsWarmed) {
      _handsWarmed = true;
      for (final String hand in <String>[zettiHandLeftAsset, zettiHandRightAsset]) {
        unawaited(precacheImage(AssetImage(hand), context).catchError((Object _) {}));
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    if (_listener != null) _stream?.removeListener(_listener!);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String asset = _asset ?? zettiCapAsset;
    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _clock,
          builder: (BuildContext context, double elapsed, Widget? child) {
            final double t = widget.reducedMotion ? 0 : elapsed;
            final Duration waiting =
                widget.waiting + Duration(milliseconds: (t * 1000).round());
            final _Pose pose = _poseFor(widget.mode, t, waiting, widget.size);
            final double lift = (-pose.dy / (widget.size * 0.16)).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                CustomPaint(painter: _ZettiGroundPainter(lift: lift)),
                Transform(
                  alignment: Alignment.bottomCenter,
                  transform: Matrix4.identity()
                    ..translateByDouble(pose.dx, pose.dy, 0, 1)
                    ..rotateZ(pose.rotation)
                    ..scaleByDouble(pose.scaleX, pose.scaleY, 1, 1),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      CustomPaint(
                        painter: _ZettiThrusterPainter(time: t, lift: lift),
                      ),
                      Image.asset(
                        asset,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                            const SizedBox.shrink(),
                      ),
                      if (_assetReady) ...<Widget>[
                        CustomPaint(painter: _ZettiFacePainter(mode: widget.mode, time: t)),
                        _hand(left: true, time: t),
                        if (widget.mode != ZettiMode.angry) _hand(left: false, time: t),
                      ],
                    ],
                  ),
                ),
                if (widget.mode == ZettiMode.angry)
                  CustomPaint(painter: _ZettiPunchPainter(time: t)),
                if (widget.mode == ZettiMode.football)
                  CustomPaint(painter: _ZettiJugglePainter(time: t)),
                if (widget.mode == ZettiMode.angry)
                  CustomPaint(painter: _WallHitPainter(time: t)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Transform pose for the mascot image, per animation mode.
class _Pose {
  const _Pose({
    this.dx = 0,
    this.dy = 0,
    this.rotation = 0,
    this.scaleX = 1,
    this.scaleY = 1,
  });

  final double dx;
  final double dy;
  final double rotation;
  final double scaleX;
  final double scaleY;
}

_Pose _poseFor(ZettiMode mode, double t, Duration waiting, double size) {
  final double impatience = (waiting.inMilliseconds / 12000).clamp(0.0, 1.0);
  final double breath = math.sin(t * 2 * math.pi * 0.28);
  switch (mode) {
    case ZettiMode.idle:
      // Gentle hover, a slow look around, and a real take-off every 12 s:
      // Zetti leaves the ground, tilts, and lands again.
      final double flightPhase = t % 12;
      final double flight = (flightPhase > 7.4 && flightPhase < 10.6)
          ? math.sin((flightPhase - 7.4) / 3.2 * math.pi)
          : 0.0;
      final double look = math.sin(t * 2 * math.pi * 0.09);
      final double tap = impatience * math.sin(t * 2 * math.pi * 3.4).abs();
      return _Pose(
        dx: look * size * 0.016 + flight * size * 0.018,
        dy: math.sin(t * 2 * math.pi * 0.34) * size * 0.007 -
            tap * size * 0.012 -
            flight * size * 0.15,
        rotation: look * 0.04 + flight * math.sin(t * 5) * 0.03,
        scaleX: 1 + breath * 0.004 - flight * 0.02,
        scaleY: 1 + breath * 0.012 - flight * 0.008,
      );
    case ZettiMode.dance:
      final double beat = t * 2 * math.pi * 1.6;
      final double hop = math.sin(beat).abs();
      return _Pose(
        dx: math.sin(t * 2 * math.pi * 0.8) * size * 0.02,
        dy: -hop * size * 0.055,
        rotation: math.sin(t * 2 * math.pi * 0.8) * 0.1,
        scaleX: 1 - hop * 0.015,
        scaleY: 1 + hop * 0.03,
      );
    case ZettiMode.football:
      // Two juggle bounces per 4 s cycle, then a short celebration hop.
      final double p = (t % 4) / 4;
      final bool celebrating = p > 0.78;
      final double juggle = (t % 2) / 2;
      return _Pose(
        dx: -size * 0.01,
        dy: celebrating
            ? -math.sin((p - 0.78) / 0.22 * math.pi) * size * 0.06
            : -math.sin(juggle * math.pi) * size * 0.008,
        rotation: celebrating
            ? math.sin(t * 12) * 0.06
            : -0.02 + math.sin(t * 2 * math.pi * 0.5) * 0.02,
        scaleY: celebrating ? 1.03 : 1,
      );
    case ZettiMode.excited:
      final double hop = math.sin(t * 2 * math.pi * 2.4).abs();
      return _Pose(
        dy: -hop * size * 0.075,
        rotation: math.sin(t * 2 * math.pi * 1.2) * 0.07,
        scaleX: 1 + (1 - hop) * 0.035,
        scaleY: 1 - (1 - hop) * 0.03,
      );
    case ZettiMode.sad:
      return _Pose(
        dy: size * 0.02 + math.sin(t * 2 * math.pi * 0.35) * size * 0.003,
        rotation: 0.04,
        scaleY: 0.985,
      );
    case ZettiMode.angry:
      // Lunge toward the right "wall" (the player's right edge) every 0.9 s.
      final double phase = (t % 0.9) / 0.9;
      final double lunge = phase < 0.45
          ? math.sin(phase / 0.45 * math.pi * 0.5)
          : 1 - (phase - 0.45) / 0.55 * 0.65;
      return _Pose(
        dx: size * 0.1 * lunge + math.sin(t * 38) * size * 0.003,
        dy: -size * 0.01 * lunge,
        rotation: 0.03 + math.sin(t * 34) * 0.006,
        scaleX: 1.015,
        scaleY: 1.015,
      );
  }
}

/// Eye/mouth overlays aligned to the bundled renders. Measured on the 1024 px
/// PNGs: eye centers at x = 39.3% / 60.6%, y = 47.9%; the glowing ovals are
/// about 5.8% wide and 8.8% tall.
const List<Offset> _eyeCenters = <Offset>[Offset(0.393, 0.479), Offset(0.606, 0.479)];
const double _eyeWidth = 0.058;
const double _eyeHeight = 0.088;

class _ZettiFacePainter extends CustomPainter {
  const _ZettiFacePainter({required this.mode, required this.time});

  final ZettiMode mode;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    switch (mode) {
      case ZettiMode.idle:
        _blink(canvas, w, h, period: 3.7, closedFrac: 0.045);
        _wink(canvas, w, h);
        break;
      case ZettiMode.dance:
      case ZettiMode.football:
        _blink(canvas, w, h, period: 4.3, closedFrac: 0.04);
        break;
      case ZettiMode.excited:
        _sparkles(canvas, w, h);
        break;
      case ZettiMode.sad:
        _sadFace(canvas, w, h);
        break;
      case ZettiMode.angry:
        _angryFace(canvas, w, h);
        break;
    }
    if (mode != ZettiMode.sad && mode != ZettiMode.angry) _antennae(canvas, w, h);
    _mouth(canvas, w, h);
  }

  void _lid(Canvas canvas, double w, double h, Offset center, {required bool wink}) {
    final Paint lid = Paint()..color = const Color(0xFF05070A);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (wink) canvas.rotate(-0.16);
    final RRect bar = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset.zero,
        width: w * (_eyeWidth + 0.02),
        height: h * (_eyeHeight + 0.012),
      ),
      Radius.circular(h * 0.05),
    );
    canvas.drawRRect(bar, lid);
    final Paint edge = Paint()
      ..color = const Color(0xFF9FF3F8).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.1, w * 0.005)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-w * 0.032, -h * 0.002),
      Offset(w * 0.032, -h * 0.002),
      edge,
    );
    canvas.restore();
  }

  void _blink(Canvas canvas, double w, double h, {required double period, required double closedFrac}) {
    final double phase = (time % period) / period;
    final int cycle = (time / period).floor();
    bool closed = phase < closedFrac;
    // Occasional double blink, like a real character.
    if (cycle % 4 == 1 && phase > 0.08 && phase < 0.08 + closedFrac) closed = true;
    if (!closed) return;
    for (final Offset c in _eyeCenters) {
      _lid(canvas, w, h, Offset(c.dx * w, c.dy * h), wink: false);
    }
  }

  void _wink(Canvas canvas, double w, double h) {
    final double phase = (time % 6.2) / 6.2;
    if (phase < 0.7 || phase > 0.86) return;
    final Offset c = _eyeCenters[1];
    _lid(canvas, w, h, Offset(c.dx * w, c.dy * h), wink: true);
  }

  void _angryFace(Canvas canvas, double w, double h) {
    final Paint brow = Paint()
      ..color = const Color(0xFFBFF6FA).withValues(alpha: 0.9)
      ..strokeWidth = math.max(1.8, w * 0.012)
      ..strokeCap = StrokeCap.round;
    // Brows slanting down toward the center.
    canvas.drawLine(Offset(w * 0.33, h * 0.404), Offset(w * 0.435, h * 0.43), brow);
    canvas.drawLine(Offset(w * 0.67, h * 0.404), Offset(w * 0.565, h * 0.43), brow);
    // Angled upper eyelids: squinting down toward the middle, not flat bars.
    final Paint lid = Paint()..color = const Color(0xFF05070A);
    final Paint edge = Paint()
      ..color = const Color(0xFF9FF3F8).withValues(alpha: 0.65)
      ..strokeWidth = math.max(1.2, w * 0.005)
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < _eyeCenters.length; i++) {
      final Offset c = _eyeCenters[i];
      final double slant = i == 0 ? 1.0 : -1.0;
      canvas.save();
      canvas.translate(c.dx * w, c.dy * h);
      canvas.rotate(slant * 0.3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(0, -h * 0.048),
            width: w * 0.084,
            height: h * 0.056,
          ),
          Radius.circular(h * 0.03),
        ),
        lid,
      );
      canvas.drawLine(
        Offset(-w * 0.034, -h * 0.02),
        Offset(w * 0.034, -h * 0.02),
        edge,
      );
      canvas.restore();
    }
  }

  void _sadFace(Canvas canvas, double w, double h) {
    // Worried brows (inner ends raised) + dimmed eyes.
    final Paint brow = Paint()
      ..color = const Color(0xFF7FB9C0).withValues(alpha: 0.85)
      ..strokeWidth = math.max(2, w * 0.012)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(w * 0.325, h * 0.438), Offset(w * 0.435, h * 0.412), brow);
    canvas.drawLine(Offset(w * 0.675, h * 0.438), Offset(w * 0.565, h * 0.412), brow);
    for (final Offset c in _eyeCenters) {
      final Paint dim = Paint()..color = const Color(0xFF04060A).withValues(alpha: 0.4);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(c.dx * w, c.dy * h),
          width: w * (_eyeWidth + 0.018),
          height: h * (_eyeHeight + 0.014),
        ),
        dim,
      );
    }
  }

  void _mouth(Canvas canvas, double w, double h) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, w * 0.011)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF9FF3F8).withValues(alpha: 0.9);
    final Offset c = Offset(w * 0.5, h * 0.552);
    final double mw = w * 0.075;
    switch (mode) {
      case ZettiMode.excited:
        canvas.drawArc(
          Rect.fromCenter(center: c, width: mw * 1.25, height: h * 0.048),
          0,
          math.pi,
          false,
          paint,
        );
        break;
      case ZettiMode.dance:
      case ZettiMode.football:
        canvas.drawArc(
          Rect.fromCenter(center: c, width: mw, height: h * 0.032),
          0.15,
          math.pi - 0.3,
          false,
          paint,
        );
        break;
      case ZettiMode.sad:
        canvas.drawArc(
          Rect.fromCenter(center: c.translate(0, h * 0.012), width: mw * 0.85, height: h * 0.026),
          math.pi + 0.2,
          math.pi - 0.4,
          false,
          paint,
        );
        break;
      case ZettiMode.angry:
        final Path zig = Path()
          ..moveTo(c.dx - mw * 0.5, c.dy)
          ..lineTo(c.dx - mw * 0.15, c.dy - h * 0.012)
          ..lineTo(c.dx + mw * 0.1, c.dy + h * 0.007)
          ..lineTo(c.dx + mw * 0.5, c.dy - h * 0.008);
        canvas.drawPath(zig, paint);
        break;
      case ZettiMode.idle:
        canvas.drawLine(
          c.translate(-mw * 0.25, 0),
          c.translate(mw * 0.25, 0),
          paint,
        );
        break;
    }
  }

  void _sparkles(Canvas canvas, double w, double h) {
    final Paint paint = Paint()..color = const Color(0xFF9FF3F8);
    const List<Offset> spots = <Offset>[
      Offset(0.16, 0.2),
      Offset(0.84, 0.16),
      Offset(0.1, 0.42),
      Offset(0.9, 0.4),
    ];
    for (int i = 0; i < spots.length; i++) {
      final double tw = 0.6 + 0.4 * math.sin(time * 10 + i * 1.7);
      final double r = w * 0.028 * tw;
      final Offset c = Offset(spots[i].dx * w, spots[i].dy * h);
      final Path star = Path()
        ..moveTo(c.dx, c.dy - r * 2)
        ..lineTo(c.dx + r * 0.45, c.dy - r * 0.45)
        ..lineTo(c.dx + r * 2, c.dy)
        ..lineTo(c.dx + r * 0.45, c.dy + r * 0.45)
        ..lineTo(c.dx, c.dy + r * 2)
        ..lineTo(c.dx - r * 0.45, c.dy + r * 0.45)
        ..lineTo(c.dx - r * 2, c.dy)
        ..lineTo(c.dx - r * 0.45, c.dy - r * 0.45)
        ..close();
      paint.color = const Color(0xFF9FF3F8).withValues(alpha: 0.35 + 0.45 * tw);
      canvas.drawPath(star, paint);
    }
  }

  /// The antenna tips are part of the render; a soft pulsing glow makes them
  /// feel powered without moving the PNG.
  void _antennae(Canvas canvas, double w, double h) {
    final double pulse = 0.5 + 0.5 * math.sin(time * 2 * math.pi * 0.9);
    final Paint glow = Paint()..color = const Color(0xFF8FF0F7).withValues(alpha: 0.18 + 0.18 * pulse);
    for (final double x in <double>[0.227, 0.773]) {
      canvas.drawCircle(Offset(w * x, h * 0.2), w * 0.018, glow);
    }
  }

  @override
  bool shouldRepaint(_ZettiFacePainter oldDelegate) =>
      oldDelegate.mode != mode || oldDelegate.time != time;
}

/// Football mode: Zetti juggles the circular loading ring instead of a ball.
class _ZettiJugglePainter extends CustomPainter {
  const _ZettiJugglePainter({required this.time});

  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double p = (time % 2) / 2;
    final double q = p < 0.5 ? p * 2 : (p - 0.5) * 2;
    final bool up = p < 0.5;
    // Keep the ring beside Zetti (right of the body) so it never covers the
    // face: it rises from beside the right boot up past the shoulder.
    final double x = (up ? 0.63 + (0.78 - 0.63) * q : 0.78 + (0.63 - 0.78) * q) * w;
    final double yBase = (up ? 0.88 - q * 0.32 : 0.56 + q * 0.32) * h;
    final double y = yBase - math.sin(q * math.pi) * h * 0.025;
    // Soft glow under the ring instead of a ground shadow while it's in the
    // air; it fades near the top of the toss.
    final Paint glow = Paint()
      ..color = const Color(0xFF9FF3F8).withValues(alpha: 0.16 * (1 - math.sin(q * math.pi) * 0.6));
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, y), width: w * 0.12, height: h * 0.11),
      glow,
    );
    // Spinning loading ring.
    final double r = w * 0.044;
    final Paint track = Paint()
      ..color = const Color(0xFF9FF3F8).withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.014
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(x, y), r, track);
    final Paint arc = Paint()
      ..color = const Color(0xFFBFF6FA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.016
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(x, y), radius: r),
      time * 9,
      math.pi * 1.35,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_ZettiJugglePainter oldDelegate) => oldDelegate.time != time;
}

/// Angry mode backdrop: cracks spider-webbing from the right edge plus shards
/// that fly off on every punch (0.9 s cycle, impact at 0.45 phase). The
/// overlay aligns the mascot to the right edge while angry, so this really is
/// the player's wall, not a box floating in the middle of the video.
class _WallHitPainter extends CustomPainter {
  const _WallHitPainter({required this.time});

  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    const double cycle = 0.9;
    final double phase = (time % cycle) / cycle;
    final Offset impact = Offset(w * 0.985, h * 0.655);

    // Crack web growing from the impact point.
    final double growth = (0.3 + phase * 0.7).clamp(0.3, 1.0);
    final Paint crack = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.55)
      ..strokeWidth = math.max(1.2, w * 0.006)
      ..strokeCap = StrokeCap.round;
    const List<List<Offset>> branches = <List<Offset>>[
      <Offset>[Offset(0, 0), Offset(-0.05, -0.08), Offset(-0.11, -0.13)],
      <Offset>[Offset(0, 0), Offset(-0.06, -0.02), Offset(-0.13, -0.03)],
      <Offset>[Offset(0, 0), Offset(-0.04, 0.06), Offset(-0.1, 0.12)],
      <Offset>[Offset(0, 0), Offset(-0.03, 0.1), Offset(-0.05, 0.19)],
      <Offset>[Offset(0, 0), Offset(-0.07, -0.13), Offset(-0.09, -0.22)],
    ];
    for (final List<Offset> branch in branches) {
      final Path path = Path()..moveTo(impact.dx, impact.dy);
      for (int i = 1; i < branch.length; i++) {
        final Offset target = impact + Offset(branch[i].dx * w * growth, branch[i].dy * h * growth);
        path.lineTo(target.dx, target.dy);
      }
      canvas.drawPath(path, crack);
    }
    // Impact burst.
    if (phase > 0.42 && phase < 0.58) {
      final Paint burst = Paint()
        ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.8)
        ..strokeWidth = math.max(1.5, w * 0.008)
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 6; i++) {
        final double a = i * math.pi / 3 + 0.4;
        final double len = w * 0.045;
        canvas.drawLine(
          impact + Offset(math.cos(a) * w * 0.02, math.sin(a) * h * 0.02),
          impact + Offset(math.cos(a) * len, math.sin(a) * len * 0.75),
          burst,
        );
      }
    }

    // Shards flying off after each impact.
    final double age = (phase - 0.45) * cycle;
    if (age > 0 && age < 0.55) {
      final Paint shard = Paint()..style = PaintingStyle.fill;
      for (int i = 0; i < 9; i++) {
        final double seed = (i * 37 % 10) / 10;
        final double vx = -(0.25 + seed * 0.5) * w;
        final double vy = -(0.15 + ((i * 53) % 10) / 10 * 0.45) * h;
        final Offset pos = impact + Offset(vx * age, vy * age + 1.6 * h * age * age);
        final double s = w * (0.012 + seed * 0.016) * (1 - age * 0.8);
        if (s <= 0) continue;
        shard.color = Color.lerp(const Color(0xFFB9BDCB), const Color(0xFF5A5E6E), seed)!
            .withValues(alpha: 1 - age * 1.6);
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(seed * 6 + age * (6 + seed * 8));
        final Path tri = Path()
          ..moveTo(-s, s * 0.6)
          ..lineTo(s * 0.8, -s * 0.4)
          ..lineTo(s * 0.3, s * 0.8)
          ..close();
        canvas.drawPath(tri, shard);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_WallHitPainter oldDelegate) => oldDelegate.time != time;
}

/// Ground shadow under the mascot; shrinks and fades as he leaves the ground
/// (dance jumps, idle flight), which sells the height without touching the
/// render itself.
class _ZettiGroundPainter extends CustomPainter {
  const _ZettiGroundPainter({required this.lift});

  /// 0 = standing, 1 = well airborne.
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final double l = lift.clamp(0.0, 1.0);
    final Paint shadow = Paint()..color = const Color(0xFF000000).withValues(alpha: 0.36 - l * 0.18);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.945),
        width: size.width * (0.44 - l * 0.14),
        height: size.height * 0.055,
      ),
      shadow,
    );
  }

  @override
  bool shouldRepaint(_ZettiGroundPainter oldDelegate) => oldDelegate.lift != lift;
}

/// Angry-only punch arm: a shaded 3D-ish limb that telescopes from Zetti's
/// right shoulder to the wall at the player's right edge. It replaces the
/// right hand layer in angry mode so the flicker reads as one arm striking,
/// not an extra limb. Same 0.9 s cycle as the lunge and wall cracks
/// (impact at phase 0.45).
class _ZettiPunchPainter extends CustomPainter {
  const _ZettiPunchPainter({required this.time});

  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double phase = (time % 0.9) / 0.9;
    final double ext = phase < 0.45
        ? math.sin(phase / 0.45 * math.pi * 0.5)
        : 1 - (phase - 0.45) / 0.55 * 0.6;
    // The baked arm from the shoulder to the wrist stays as the upper arm;
    // this layer is a telescoping forearm that extends from that wrist, so
    // the punch reads as one arm stretching rather than a second limb.
    final Offset wrist = Offset(w * 0.655, h * 0.79);
    final Offset elbow = wrist + Offset(w * (0.05 + ext * 0.07), -h * (0.02 + ext * 0.03));
    final Offset fist = elbow + Offset(w * (0.05 + ext * 0.11), -h * (0.015 + ext * 0.07));
    final Paint limb = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[Color(0xFF414554), Color(0xFF15161D)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..strokeWidth = w * 0.05
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(wrist, elbow, limb);
    canvas.drawLine(elbow, fist, limb);
    // Elbow joint and fist.
    canvas.drawCircle(elbow, w * 0.026, Paint()..color = const Color(0xFF1B1C25));
    canvas.drawCircle(
      fist,
      w * 0.036,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0xFF4A4E5E), Color(0xFF17181F)],
        ).createShader(Rect.fromCircle(center: fist, radius: w * 0.04)),
    );
    canvas.drawCircle(
      fist + Offset(w * 0.012, -h * 0.01),
      w * 0.01,
      Paint()..color = const Color(0xFF9FF3F8).withValues(alpha: 0.85),
    );
    if (ext > 0.92) {
      final Paint flash = Paint()
        ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.8)
        ..strokeWidth = math.max(1.4, w * 0.007)
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 5; i++) {
        final double a = -0.9 + i * 0.45;
        canvas.drawLine(
          fist + Offset(math.cos(a) * w * 0.03, math.sin(a) * h * 0.03),
          fist + Offset(math.cos(a) * w * (0.06 + 0.01 * i), math.sin(a) * h * 0.06),
          flash,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ZettiPunchPainter oldDelegate) => oldDelegate.time != time;
}

/// Reaction thruster glow under the boots during take-off and hover. It lives
/// inside the mascot's transform, so the glow and sparks travel with Zetti
/// while the ground shadow stays behind and shrinks. Makes the little flight
/// read as powered hover rather than a cut-out sliding upward.
class _ZettiThrusterPainter extends CustomPainter {
  const _ZettiThrusterPainter({required this.time, required this.lift});

  final double time;
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    // Only during real take-off/hover (idle flight peaks at lift ~0.94);
    // ordinary dance hops top out around 0.35 and stay on their legs.
    if (lift <= 0.5) return;
    final double w = size.width;
    final double h = size.height;
    final double a = ((lift - 0.5) / 0.45).clamp(0.0, 1.0);
    // One soft pooled glow under both boots, plus two brighter cores.
    final Rect pool = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.952),
      width: w * 0.24,
      height: h * 0.085,
    );
    canvas.drawOval(
      pool,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            const Color(0xFF9FF3F8).withValues(alpha: 0.32 * a),
            const Color(0xFF9FF3F8).withValues(alpha: 0.12 * a),
            const Color(0xFF9FF3F8).withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(pool),
    );
    for (final double fx in <double>[0.425, 0.575]) {
      final Offset c = Offset(w * fx, h * 0.94);
      final Rect core = Rect.fromCircle(center: c, radius: w * 0.03);
      canvas.drawCircle(
        c,
        w * 0.03,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              const Color(0xFFDFFCFF).withValues(alpha: 0.32 * a),
              const Color(0xFF9FF3F8).withValues(alpha: 0.0),
            ],
          ).createShader(core),
      );
    }
    // A few sparks dripping from the boots while airborne.
    for (int i = 0; i < 6; i++) {
      final double p = (time * 2.2 + i * 0.37) % 1;
      final double x = (i.isEven ? 0.425 : 0.575) * w + math.sin((time * 6 + i) * 2) * w * 0.015;
      final double y = h * (0.965 + p * 0.045);
      final double alpha = (1 - p) * a * 0.55;
      if (alpha <= 0.02) continue;
      canvas.drawCircle(
        Offset(x, y),
        w * 0.006 * (1 - p * 0.5),
        Paint()..color = const Color(0xFF9FF3F8).withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_ZettiThrusterPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.lift != lift;
}
