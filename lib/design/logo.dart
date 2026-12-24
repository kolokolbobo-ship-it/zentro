import 'package:material_ui/material_ui.dart';

import 'logo_paths.dart';
import 'tokens.dart';

final Path _top = zentroMarkTopPath();
final Path _bottom = zentroMarkBottomPath();
final Path _word = zentroWordPath();

/// The Zentro mark: a Z made of two equal halves, one turned by half a circle.
/// The upper hands over to the lower, as one stream does to the next.
class ZMark extends StatelessWidget {
  const ZMark({super.key, this.size = 32, this.color, this.accent, this.semanticLabel = 'Zentro'});

  final double size;

  /// The upper half; the lower follows it unless [accent] is given.
  final Color? color;
  final Color? accent;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Semantics(
      label: semanticLabel,
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: _LogoPainter(color ?? c.text, accent ?? color ?? c.accent),
      ),
    );
  }
}

/// The mark with the name. [size] is the height of the capital letters.
class ZLogo extends StatelessWidget {
  const ZLogo({super.key, this.size = 20});

  final double size;

  /// The mark beside capitals that are 100 high.
  static const double _mark = 190;
  static const double _gap = 56;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Semantics(
      label: 'Zentro',
      image: true,
      container: true,
      child: CustomPaint(
        size: Size(_mark + _gap + zentroWordWidth, _mark) * (size / 100),
        painter: _LogoPainter(c.text, c.accent, word: true),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.ink, this.accent, {this.word = false});

  final Color ink;
  final Color accent;
  final bool word;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.height / 100);
    canvas.drawPath(_top, Paint()..color = ink);
    canvas.drawPath(_bottom, Paint()..color = accent);
    canvas.restore();
    if (!word) return;
    canvas.scale(size.height / ZLogo._mark);
    canvas.translate(ZLogo._mark + ZLogo._gap, (ZLogo._mark - 100) / 2);
    canvas.drawPath(_word, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.ink != ink || old.accent != accent || old.word != word;
}

/// The app icon, drawn the way the system shows it.
class ZAppTile extends StatelessWidget {
  const ZAppTile({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: ZBrand.violet,
      borderRadius: BorderRadius.circular(size * 0.225),
    ),
    child: ZMark(size: size * 0.52, color: Colors.white, accent: ZBrand.black),
  );
}
