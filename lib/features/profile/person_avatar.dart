import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../design/logo_paths.dart';

/// How many drawn pictures there are. The server accepts the same number.
const int avatarPresets = 12;

/// The picture of an account or of the guest: a photo, one of the drawn ones,
/// or the first letter of the name.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.name, required this.avatar, required this.size, this.photo});

  final String name;
  final String avatar;
  final double size;
  final Uint8List? photo;

  @override
  Widget build(BuildContext context) {
    final int? preset = avatar.startsWith('preset:') ? int.tryParse(avatar.substring(7)) : null;
    if (preset != null && preset < avatarPresets) {
      return SizedBox.square(
        dimension: size,
        child: ClipOval(child: CustomPaint(painter: _PresetPainter(preset))),
      );
    }
    final Uint8List? image = avatar.startsWith('photo:') ? photo : null;
    if (image != null) {
      return ClipOval(
        child: Image.memory(
          image,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => ZAvatar(url: '', name: name, size: size),
        ),
      );
    }
    return ZAvatar(url: '', name: name, size: size);
  }
}

/// Six figures from the world of a player, each in two pairs of colours.
class _PresetPainter extends CustomPainter {
  const _PresetPainter(this.preset);

  final int preset;

  static const List<(Color, Color)> _colors = <(Color, Color)>[
    (Color(0xFF6A3BF5), Color(0xFFC8B5FF)), (Color(0xFFC8B5FF), Color(0xFF000000)), //
    (Color(0xFFF2BC6B), Color(0xFF3A2A7A)), (Color(0xFF1F6F6B), Color(0xFFF7F4FF)), //
    (Color(0xFFE2566B), Color(0xFFFBE3C8)), (Color(0xFF45415A), Color(0xFFA99DFF)), //
    (Color(0xFFF7F4FF), Color(0xFF6A3BF5)), (Color(0xFF3A2A7A), Color(0xFFF2BC6B)), //
    (Color(0xFF6FA8FF), Color(0xFF000000)), (Color(0xFFFBE3C8), Color(0xFFE2566B)), //
    (Color(0xFF000000), Color(0xFFC8B5FF)), (Color(0xFFB9E4C9), Color(0xFF1F6F6B)), //
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final (Color ground, Color figure) = _colors[preset];
    canvas
      ..save()
      ..scale(size.width / 100)
      ..drawColor(ground, BlendMode.src);
    final Paint paint = Paint()
      ..color = figure
      ..isAntiAlias = true;
    void place(Path path, double x, double y, double scale, {double turn = 0}) {
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(turn)
        ..scale(scale);
      canvas.drawPath(path.shift(const Offset(-45, -50)), paint);
      canvas.restore();
    }

    switch (preset % 6) {
      case 0: // play
        place(zentroPlayPath(), 53, 50, 0.52);
      case 1: // forward and back
        place(zentroPlayPath(), 62, 36, 0.36);
        place(zentroPlayPath(), 38, 64, 0.36, turn: math.pi);
      case 2: // a record
        canvas.drawCircle(const Offset(50, 50), 33, paint);
        canvas.drawCircle(const Offset(50, 50), 13, Paint()..color = ground);
        canvas.drawCircle(const Offset(50, 50), 4, paint);
      case 3: // sound
        for (final (int i, double height) in const <double>[22, 46, 30, 56, 18].indexed) {
          canvas.drawRect(Rect.fromCenter(center: Offset(26 + i * 12, 50), width: 7, height: height), paint);
        }
      case 4: // a screen at sunset
        canvas.drawArc(const Rect.fromLTRB(26, 28, 74, 76), math.pi, math.pi, true, paint);
        canvas.drawRect(const Rect.fromLTRB(18, 58, 82, 64), paint);
        canvas.drawRect(const Rect.fromLTRB(30, 70, 70, 76), paint);
      case 5: // fast forward
        place(zentroPlayPath(), 38, 50, 0.38);
        place(zentroPlayPath(), 66, 50, 0.38);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PresetPainter old) => old.preset != preset;
}

/// Makes a square JPEG of at most 16 KB out of any picture the system can
/// read: that is all the account keeps, and all a circle of this size needs.
/// Throws when it is not a picture.
Future<Uint8List> preparePhoto(Uint8List source) async {
  const int side = 160;
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(source);
  // The shorter side gets the final size, so a huge photo never takes the
  // memory it would need in full.
  final ui.Codec codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (int width, int height) => width < height
        ? ui.TargetImageSize(width: side, height: math.max(side, (height * side / width).round()))
        : ui.TargetImageSize(height: side, width: math.max(side, (width * side / height).round())),
  );
  final ui.Image image = (await codec.getNextFrame()).image;
  try {
    final int width = image.width;
    final int height = image.height;
    final ByteData pixels = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
    final Uint8List rgba = pixels.buffer.asUint8List();
    return await Isolate.run(() {
      final img.Image whole = img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4);
      final img.Image square = img.Image(width: side, height: side);
      // JPEG has no transparency.
      img.fill(square, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(square, whole, dstX: (side - width) ~/ 2, dstY: (side - height) ~/ 2);
      for (int quality = 88; ; quality -= 12) {
        final Uint8List jpeg = img.encodeJpg(square, quality: quality);
        if (jpeg.length <= 16 * 1024 || quality <= 16) return jpeg;
      }
    });
  } finally {
    image.dispose();
    codec.dispose();
  }
}
