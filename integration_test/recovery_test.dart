import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/playback/source_manager.dart';
import 'package:zentro/playback/sources/video_source.dart';

/// Gives a dead address first and a working one after that.
class _FlakySource implements VideoSource {
  _FlakySource(this.base, {required this.deadAttempts});

  final String base;
  int deadAttempts;
  int calls = 0;

  @override
  String get id => 'flaky';
  @override
  String get label => 'flaky';
  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    calls++;
    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: calls <= deadAttempts ? '$base/gone' : '$base/sound.wav',
    );
  }
}

/// A minute of silence.
Uint8List _wav() {
  const int rate = 8000;
  const int size = rate * 60;
  final ByteData head = ByteData(44);
  void text(int at, String s) {
    for (int i = 0; i < s.length; i++) {
      head.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  head.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVEfmt ');
  head.setUint32(16, 16, Endian.little);
  head.setUint16(20, 1, Endian.little);
  head.setUint16(22, 1, Endian.little);
  head.setUint32(24, rate, Endian.little);
  head.setUint32(28, rate, Endian.little);
  head.setUint16(32, 1, Endian.little);
  head.setUint16(34, 8, Endian.little);
  text(36, 'data');
  head.setUint32(40, size, Endian.little);
  return Uint8List.fromList(<int>[...head.buffer.asUint8List(), ...List<int>.filled(size, 128)]);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  late HttpServer server;
  late String base;

  setUpAll(() async {
    final Uint8List sound = _wav();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((HttpRequest request) async {
      final HttpResponse out = request.response;
      if (request.uri.path == '/gone') {
        out.statusCode = HttpStatus.forbidden;
      } else {
        final RegExpMatch? range = RegExp(r'bytes=(\d+)-').firstMatch(request.headers.value('range') ?? '');
        final int from = range == null ? 0 : int.parse(range.group(1)!);
        out.headers.contentType = ContentType('audio', 'wav');
        out.headers.set('Accept-Ranges', 'bytes');
        if (range != null) {
          out.statusCode = HttpStatus.partialContent;
          out.headers.set('Content-Range', 'bytes $from-${sound.length - 1}/${sound.length}');
        }
        out.contentLength = sound.length - from;
        out.add(Uint8List.sublistView(sound, from));
      }
      try {
        await out.close();
      } on Object {
        // The player hung up.
      }
    });
  });
  tearDownAll(() => server.close(force: true));

  Future<(PlaybackController, _FlakySource)> play(
    WidgetTester tester, {
    required bool autoplay,
    Duration startAt = Duration.zero,
  }) async {
    final _FlakySource source = _FlakySource(base, deadAttempts: 2);
    final PlaybackController player = PlaybackController(
      sourceManager: SourceManager(sources: <VideoSource>[source], probeUrls: false),
      autoplay: autoplay,
    );
    await tester.pumpWidget(const SizedBox());
    // Not awaited: the player needs frames to get ready, and pump draws them.
    unawaited(player.load('x', startAt: startAt));
    final Stopwatch w = Stopwatch()..start();
    while (w.elapsed.inSeconds < 20) {
      await tester.pump(const Duration(milliseconds: 100));
      if (player.snapshot.isPlaying && player.snapshot.position > startAt + const Duration(seconds: 1)) break;
      if (!autoplay && source.calls > 2 && w.elapsed.inSeconds > 6) break;
    }
    return (player, source);
  }

  testWidgets('a stream that dies at the start still ends up playing, from the same place', (
    WidgetTester tester,
  ) async {
    final (PlaybackController player, _FlakySource source) = await play(
      tester,
      autoplay: true,
      startAt: const Duration(seconds: 20),
    );
    expect(source.calls, greaterThan(2));
    expect(player.snapshot.error, isNull);
    expect(player.snapshot.isPlaying, isTrue);
    expect(player.snapshot.position, greaterThanOrEqualTo(const Duration(seconds: 20)));
    player.dispose();
  });

  testWidgets('with autoplay off, recovering does not start the video', (WidgetTester tester) async {
    final (PlaybackController player, _FlakySource source) = await play(tester, autoplay: false);
    expect(source.calls, greaterThan(2));
    expect(player.snapshot.isPlaying, isFalse);
    player.dispose();
  });
}
