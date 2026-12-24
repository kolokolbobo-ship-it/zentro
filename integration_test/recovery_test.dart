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
  _FlakySource(this.base, {required this.deadAttempts, this.dead = 'gone'});

  final String base;
  int deadAttempts;
  final String dead;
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
      videoUrl: calls <= deadAttempts ? '$base/$dead' : '$base/sound.mp3',
    );
  }
}

/// A minute of silence as MP3: the player opens only what a video site serves.
/// Each frame is 36 ms at 8 kbit/s, and a frame of zeros is silent.
Uint8List _silence() => Uint8List.fromList(<int>[
  for (int i = 0; i < 1667; i++) ...<int>[0xff, 0xf3, 0x18, 0xc0, ...List<int>.filled(32, 0)],
]);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  late HttpServer server;
  late String base;

  setUpAll(() async {
    final Uint8List sound = _silence();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((HttpRequest request) async {
      final HttpResponse out = request.response;
      if (request.uri.path == '/cut.mp3') {
        // Promises a minute and hangs up after two seconds of it.
        final Socket socket = await out.detachSocket(writeHeaders: false);
        socket.write('HTTP/1.1 200 OK\r\nContent-Type: audio/mpeg\r\nContent-Length: ${sound.length}\r\n\r\n');
        socket.add(sound.sublist(0, sound.length ~/ 30));
        await socket.flush();
        socket.destroy();
        return;
      }
      if (request.uri.path == '/gone') {
        out.statusCode = HttpStatus.forbidden;
      } else {
        final RegExpMatch? range = RegExp(r'bytes=(\d+)-').firstMatch(request.headers.value('range') ?? '');
        final int from = range == null ? 0 : int.parse(range.group(1)!);
        out.headers.contentType = ContentType('audio', 'mpeg');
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

  testWidgets('a stream that breaks off is not the end of the video', (WidgetTester tester) async {
    final _FlakySource source = _FlakySource(base, deadAttempts: 1, dead: 'cut.mp3');
    final PlaybackController player = PlaybackController(
      sourceManager: SourceManager(sources: <VideoSource>[source], probeUrls: false),
    );
    await tester.pumpWidget(const SizedBox());
    unawaited(player.load('x'));
    bool ended = false;
    final Stopwatch w = Stopwatch()..start();
    while (w.elapsed.inSeconds < 20 && !(source.calls > 1 && player.snapshot.position > const Duration(seconds: 4))) {
      await tester.pump(const Duration(milliseconds: 100));
      ended |= player.snapshot.status == PlaybackStatus.ended;
    }
    expect(ended, isFalse);
    expect(source.calls, 2);
    expect(player.snapshot.isPlaying, isTrue);
    expect(player.snapshot.position, lessThan(const Duration(seconds: 15)));

    // The real end still is one.
    await player.seek(const Duration(seconds: 58));
    final Stopwatch end = Stopwatch()..start();
    while (end.elapsed.inSeconds < 10 && player.snapshot.status != PlaybackStatus.ended) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(player.snapshot.status, PlaybackStatus.ended);
    expect(source.calls, 2);
    player.dispose();
  });

  testWidgets('with autoplay off, recovering does not start the video', (WidgetTester tester) async {
    final (PlaybackController player, _FlakySource source) = await play(tester, autoplay: false);
    expect(source.calls, greaterThan(2));
    expect(player.snapshot.isPlaying, isFalse);
    player.dispose();
  });
}
