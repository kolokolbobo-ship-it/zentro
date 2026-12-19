import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/design/zetti_mascot.dart';

final String _outDir = '${Directory.systemTemp.path}/zetti_frames';

Future<void> _capture(WidgetTester tester, String name) async {
  final RenderRepaintBoundary boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey<String>('shot')));
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: 2);
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    final File file = File('$_outDir\\$name.png');
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _shot(WidgetTester tester, ZettiMode mode, Duration at, String name) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ColoredBox(
        color: const Color(0xFF0B0C10),
        child: Center(
          child: RepaintBoundary(
            key: const ValueKey<String>('shot'),
            child: SizedBox(
              width: 360,
              height: 360,
              child: ZettiMascot(mode: mode, size: 300),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
  });
  await tester.pump(at);
  await _capture(tester, name);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('render zetti frames', (WidgetTester tester) async {
    Directory(_outDir).createSync(recursive: true);
    await _shot(tester, ZettiMode.idle, const Duration(milliseconds: 600), 'idle');
    await _shot(tester, ZettiMode.idle, const Duration(milliseconds: 8700), 'idle_flight');
    await _shot(tester, ZettiMode.dance, const Duration(milliseconds: 400), 'dance');
    await _shot(tester, ZettiMode.football, const Duration(milliseconds: 500), 'football');
    await _shot(tester, ZettiMode.excited, const Duration(milliseconds: 300), 'excited');
    await _shot(tester, ZettiMode.sad, const Duration(milliseconds: 300), 'sad');
    await _shot(tester, ZettiMode.idle, const Duration(milliseconds: 4700), 'idle_wink');
    await _shot(tester, ZettiMode.dance, const Duration(milliseconds: 250), 'dance2');
    await _shot(tester, ZettiMode.angry, const Duration(milliseconds: 450), 'angry');
  });
}
