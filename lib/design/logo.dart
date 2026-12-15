import 'dart:ui' show FontVariation;

import 'package:material_ui/material_ui.dart';

/// The Zentro monogram: a bold geometric Z with a play-shaped aperture.
/// Drawn as a vector at any size, with a true transparent notch.
class ZMark extends StatelessWidget {
  const ZMark({super.key, this.size = 32, this.color, this.semanticLabel = 'Zentro'});

  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final Color resolved = color ?? ZMarkColor.of(context);
    return Semantics(
      label: semanticLabel,
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _ZMarkPainter(color: resolved)),
      ),
    );
  }
}

/// Resolves the mark color from the surrounding surface. Inline marks sit on
/// `surface`, while app-bar marks sit on `bg`.
abstract final class ZMarkColor {
  static Color of(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    return brightness == Brightness.dark
        ? const Color(0xFFF5F7FC)
        : const Color(0xFF0B0E14);
  }
}

class _ZMarkPainter extends CustomPainter {
  const _ZMarkPainter({required this.color});

  final Color color;

  // Tight artwork bounds around the Z. The path below uses the 1024 artwork
  // coordinate space; translating by -220 and scaling by 584 makes it fill the
  // widget exactly.
  static const double _min = 220;
  static const double _extent = 584;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = size.shortestSide / _extent;
    canvas.save();
    canvas.scale(scale);
    canvas.translate(-_min, -_min);

    final Path z = Path()
      ..moveTo(286, 286)
      ..lineTo(738, 286)
      ..lineTo(286, 738)
      ..lineTo(738, 738);

    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 132
      ..strokeJoin = StrokeJoin.miter
      ..strokeCap = StrokeCap.butt
      ..color = color
      ..isAntiAlias = true;

    final Path notch = Path()
      ..moveTo(470, 440)
      ..lineTo(470, 584)
      ..lineTo(614, 512)
      ..close();

    canvas.saveLayer(const Rect.fromLTWH(0, 0, 1024, 1024), Paint());
    canvas.drawPath(z, stroke);
    canvas.drawPath(notch, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ZMarkPainter oldDelegate) => oldDelegate.color != color;
}

/// Horizontal lockup used in the app bar, onboarding and splash.
class ZLogo extends StatelessWidget {
  const ZLogo({
    super.key,
    this.size = 34,
    this.color,
    this.showWordmark = true,
    this.wordmarkColor,
  });

  final double size;
  final Color? color;
  final bool showWordmark;
  final Color? wordmarkColor;

  @override
  Widget build(BuildContext context) {
    final Color resolved = color ?? ZMarkColor.of(context);
    final Color textColor = wordmarkColor ?? resolved;
    return Semantics(
      label: 'Zentro',
      container: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          ZMark(size: size, color: resolved, semanticLabel: null),
          if (showWordmark) ...<Widget>[
            SizedBox(width: size * 0.44),
            Text(
              'ZENTRO',
              style: TextStyle(
                fontFamily: 'Sora',
                fontSize: size * 0.94,
                height: 1,
                letterSpacing: size * 0.125,
                fontWeight: FontWeight.w600,
                fontVariations: const <FontVariation>[FontVariation('wght', 600)],
                color: textColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Rounded app tile. Used for splash, onboarding and about; platform icons are
/// generated from the same exported artwork.
class ZAppTile extends StatelessWidget {
  const ZAppTile({super.key, this.size = 96, this.showGlow = true});

  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.226),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const <Color>[Color(0xFF1B2233), Color(0xFF0E121B), Color(0xFF080A0F)]
              : const <Color>[Color(0xFFFFFFFF), Color(0xFFF0F2F8)],
        ),
        border: Border.all(
          color: dark ? const Color(0x26FFFFFF) : const Color(0xFFE3E7F0),
          width: 1,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF8474FF).withValues(alpha: dark ? 0.12 : 0.08),
            blurRadius: size * 0.35,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (showGlow)
            Positioned(
              top: size * 0.12,
              child: Container(
                width: size * 0.62,
                height: size * 0.62,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      const Color(0xFF8474FF).withValues(alpha: 0.18),
                      const Color(0xFF8474FF).withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ZMark(size: size * 0.54, color: dark ? const Color(0xFFF5F7FC) : const Color(0xFF0B0E14)),
        ],
      ),
    );
  }
}
