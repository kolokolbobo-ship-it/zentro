import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/engine/zentro_engine.dart';
import 'package:zentro/playback/engine_limits.dart';

/// The whole way from YouTube through the engine into the libmpv of the
/// Windows build. Runs with `flutter test --dart-define=ZENTRO_LIVE=true`.
void main() {
  final File library = File('build/windows/x64/libmpv/libmpv-2.dll');
  final Object skip = const bool.fromEnvironment('ZENTRO_LIVE') && library.existsSync()
      ? false
      : 'needs the network and a Windows build';
  setUpAll(() {
    if (skip == false) MediaKit.ensureInitialized(libmpv: library.absolute.path);
  });

  test('a preloaded beginning goes to libmpv without a second download', () async {
    final Map<String, Object?> info =
        (await ZentroEngine.ask(<String, Object?>{'do': 'resolve', 'provider': 'youtube', 'id': '0e3GPea1Tyg'}))! as Map<String, Object?>;
    EngineFile file(String list, bool Function(Map<String, Object?>) test) {
      final Map<String, Object?> s = (info[list]! as List<Object?>).cast<Map<String, Object?>>().firstWhere(test);
      return EngineFile(url: s['url']! as String, size: s['size']! as int, indexEnd: s['indexEnd'] as int?, bitrate: s['bitrate']! as int);
    }

    final EngineFile picture = file('video', (Map<String, Object?> s) => s['height'] == 1080 && s['container'] == 'mp4');
    final EngineFile sound = file('audio', (Map<String, Object?> s) => s['language'] == 'ru' && s['container'] == 'mp4');
    final List<int> ahead = await Future.wait(<Future<int>>[
      ZentroEngine.preload(picture, length: const Duration(seconds: 2)),
      ZentroEngine.preload(sound, length: const Duration(seconds: 2)),
    ]);

    final Player player = Player();
    try {
      final NativePlayer engine = player.platform! as NativePlayer;
      await engine.setProperty('ao', 'null');
      await engine.setProperty('vid', 'auto');
      await limitEngine(player, roots: File('assets/certs/roots.pem').absolute.path);
      expect(await ZentroEngine.attach(player), isTrue);
      final Stopwatch clock = Stopwatch()..start();
      final String address = await ZentroEngine.addressOf(picture);
      await ZentroEngine.admit(player, address);
      await player.open(Media(address));
      await player.setAudioTrack(AudioTrack.uri(await ZentroEngine.addressOf(sound)));
      await player.stream.position.firstWhere((Duration at) => at > const Duration(seconds: 4)).timeout(const Duration(seconds: 15));
      // ignore: avoid_print
      print('played 4 s after ${clock.elapsedMilliseconds} ms');
      expect(await engine.getProperty('video-params/h'), '1080');
      expect(await engine.getProperty('audio-params/samplerate'), isNotEmpty);
      await player.seek(const Duration(minutes: 20));
      await player.stream.position
          .firstWhere((Duration at) => at > const Duration(minutes: 20, seconds: 1))
          .timeout(const Duration(seconds: 15));
      final List<Map<String, Object?>> stats = await ZentroEngine.stats();
      for (final (int i, EngineFile f) in <EngineFile>[picture, sound].indexed) {
        final Map<String, Object?> s = stats.firstWhere((Map<String, Object?> s) => s['url'] == f.url);
        // ignore: avoid_print
        print('head ${s['head']}, ahead ${s['loadedAhead']}, served ${s['servedFromHead']}, playing ${s['loadedPlaying']}, twice ${s['loadedTwice']}');
        expect(s['loadedAhead'], ahead[i]);
        expect(s['servedFromHead'], greaterThanOrEqualTo(ahead[i]));
        expect(s['loadedTwice'], 0);
      }
    } finally {
      await player.dispose();
    }
  }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));

  test('a cancelled question ends at once', () async {
    final RequestCanceller canceller = RequestCanceller();
    final Future<Object?> answer =
        ZentroEngine.ask(<String, Object?>{'do': 'resolve', 'provider': 'youtube', 'id': 'aqz-KE-bpKQ'}, canceller: canceller);
    canceller.cancel();
    await expectLater(answer, throwsA(isA<EngineFailure>().having((EngineFailure e) => e.code, 'code', 'cancelled')));
  }, skip: skip);
}
