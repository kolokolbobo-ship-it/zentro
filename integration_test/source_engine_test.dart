import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/engine/zentro_engine.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/playback/preloader.dart';
import 'package:zentro/playback/source_manager.dart';
import 'package:zentro/playback/sources/engine_source.dart';
import 'package:zentro/playback/sources/explode_source.dart';
import 'package:zentro/playback/sources/video_source.dart';

/// Every source with the real servers and the real player, on Windows and on
/// Android, and how long it all takes. ZENTRO_PART picks one part of it.
///
/// flutter test integration_test/source_engine_test.dart -d windows
const String _part = String.fromEnvironment('ZENTRO_PART');

/// Seconds between the cover and the click.
const int _look = int.fromEnvironment('ZENTRO_LOOK', defaultValue: 1);
const String _dubbed = '0e3GPea1Tyg';

/// YouTube lets known videos through more willingly: to an emulator it often
/// answers "confirm you're not a bot" for the rest.
const String _known = 'dQw4w9WgXcQ';

/// Of different channels, lengths and years, each with 1080p.
const List<String> _videos = <String>[
  'aqz-KE-bpKQ', 'M7lc1UVf-VE', '9bZkp7q19f0', 'kJQP7kiw5Fk', 'dQw4w9WgXcQ', 'OPf0YbXqDm0', 'JGwWNGJdvx8', 'fJ9rUzIMcZQ',
  'YQHsXMglC9A', 'RgKAFK5djSk', //
];

class _Dead implements VideoSource {
  @override
  String get id => 'dead';
  @override
  String get label => 'dead';
  @override
  bool get supportedOnCurrentPlatform => true;
  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async =>
      throw PlaybackSourceException('no connection');
}

String _numbers(List<int> all) {
  final List<int> s = List<int>.of(all)..sort();
  return s.isEmpty ? 'none' : 'median ${s[s.length ~/ 2]}, min ${s.first}, max ${s.last} ms (n=${s.length})';
}

void _say(String text) {
  // ignore: avoid_print
  print('CHECK $text');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  setUpAll(() async {
    if (!Platform.isAndroid) return;
    androidEmulatorPlayback = await const MethodChannel('app.zentro/device').invokeMethod<bool>('isEmulator') ?? false;
  });

  /// A player on the screen, silent.
  Future<PlaybackController> open(WidgetTester tester, List<VideoSource> sources, {String language = originalAudio, SourceManager? manager}) async {
    final PlaybackController c = PlaybackController(sourceManager: manager ?? SourceManager(sources: sources), audioLanguage: language);
    await tester.pumpWidget(MaterialApp(home: Center(child: Video(controller: c.videoController, controls: NoVideoControls))));
    // Waits for the first frame.
    unawaited(c.setVolume(0));
    return c;
  }

  Future<bool> until(WidgetTester tester, bool Function() done, {int seconds = 30}) async {
    final Stopwatch w = Stopwatch()..start();
    while (!done()) {
      if (w.elapsed.inSeconds >= seconds) return false;
      await tester.pump(const Duration(milliseconds: 10));
    }
    return true;
  }

  Future<int?> firstFrame(WidgetTester tester, PlaybackController c, String id) async {
    final Stopwatch w = Stopwatch()..start();
    unawaited(c.load(id));
    final bool ok = await until(tester, () => c.snapshot.position > Duration.zero || c.snapshot.hasError);
    return ok && !c.snapshot.hasError ? w.elapsedMilliseconds : null;
  }

  Future<void> close(WidgetTester tester, PlaybackController c) async {
    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Plays from the start, and from the middle, and with another quality.
  Future<void> plays(WidgetTester tester, String name, VideoSource source, String id) async {
    final PlaybackController c = await open(tester, <VideoSource>[source]);
    final NativePlayer engine = c.videoController.player.platform! as NativePlayer;
    final int? first = await firstFrame(tester, c, id);
    expect(first, isNotNull, reason: '$name: ${c.snapshot.errorDetail}');
    expect(await until(tester, () => c.snapshot.position.inSeconds >= 3), isTrue, reason: '$name does not go on');
    final String height = await engine.getProperty('video-params/h');
    final Duration middle = c.snapshot.duration ~/ 2;
    await c.seek(middle);
    expect(
      await until(tester, () => c.snapshot.isPlaying && c.snapshot.position > middle + const Duration(milliseconds: 700)),
      isTrue,
      reason: '$name does not seek',
    );
    final PlaybackQuality? other = c.snapshot.qualities.where((PlaybackQuality q) => q.height == 480).firstOrNull;
    if (other != null) {
      await c.selectQuality(other.id);
      final Duration from = c.snapshot.position;
      expect(
        await until(tester, () => c.snapshot.isPlaying && c.snapshot.position > from + const Duration(milliseconds: 700)),
        isTrue,
        reason: '$name at 480p: from $from at ${c.snapshot.position} playing ${c.snapshot.isPlaying} buffering ${c.snapshot.isBuffering} ${c.snapshot.errorDetail} '
            'vo=${await engine.getProperty('current-vo')} pause=${await engine.getProperty('pause')} core-idle=${await engine.getProperty('core-idle')} seeking=${await engine.getProperty('seeking')} '
            'pts=${await engine.getProperty('time-pos')} audio=${await engine.getProperty('audio-pts')} cache=${await engine.getProperty('demuxer-cache-duration')} dec=${await engine.getProperty('hwdec-current')}',
      );
      expect(await engine.getProperty('video-params/h'), '480');
    }
    final Duration sound = Duration(milliseconds: ((double.tryParse(await engine.getProperty('audio-pts')) ?? 0) * 1000).round());
    expect((sound - c.snapshot.position).inMilliseconds.abs(), lessThan(1000), reason: '$name: the sound is elsewhere');
    int twice = 0;
    for (final Map<String, Object?> f in await ZentroEngine.stats()) {
      twice += f['loadedTwice']! as int;
    }
    expect(twice, 0);
    _say('$name: first frame $first ms, ${c.snapshot.selectedQuality?.label} height $height, qualities ${c.snapshot.qualities.length}, '
        'sounds ${c.snapshot.audioTracks.length}, subtitles ${c.snapshot.subtitles.length}, loaded twice $twice');
    await close(tester, c);
  }

  Future<String> peertubeVideo() async {
    final Map<Object?, Object?> page = (await ZentroEngine.ask(<String, Object?>{'do': 'search', 'provider': 'peertube', 'text': 'Sprite Fright Blender'}))! as Map<Object?, Object?>;
    return ((page['videos']! as List<Object?>).first! as Map<Object?, Object?>)['id']! as String;
  }

  bool skip(String part) => _part.isNotEmpty && !_part.split(',').contains(part);

  testWidgets('YouTube', (WidgetTester t) => plays(t, 'youtube', const EngineSource.youtube(), _known), skip: skip('sources'));
  testWidgets('Invidious', (WidgetTester t) => plays(t, 'invidious', const EngineSource.invidious(), _known), skip: skip('sources'));
  testWidgets('PeerTube', (WidgetTester t) async => plays(t, 'peertube', const EngineSource.peertube(), await peertubeVideo()), skip: skip('sources'));
  testWidgets('the old way still works beside them', (WidgetTester t) => plays(t, 'explode', const ExplodeSource(), _known), skip: skip('sources'));

  testWidgets('a broadcast', (WidgetTester tester) async {
    final Map<Object?, Object?> page = (await ZentroEngine.ask(<String, Object?>{'do': 'search', 'provider': 'youtube', 'text': 'news live stream 24/7'}))! as Map<Object?, Object?>;
    final String id = (page['videos']! as List<Object?>).cast<Map<Object?, Object?>>().firstWhere((Map<Object?, Object?> v) => v['isLive'] == true)['id']! as String;
    final PlaybackController c = await open(tester, <VideoSource>[const EngineSource.youtube()]);
    unawaited(c.load(id, live: true));
    expect(await until(tester, () => c.snapshot.isPlaying && c.snapshot.position > Duration.zero), isTrue, reason: '$id ${c.snapshot.errorDetail}');
    final Duration from = c.snapshot.position;
    expect(await until(tester, () => c.snapshot.position > from + const Duration(seconds: 3)), isTrue);
    _say('broadcast $id plays');
    await close(tester, c);
  }, skip: skip('sources'));

  testWidgets('a voice-over is changed while it plays', (WidgetTester tester) async {
    final PlaybackController c = await open(tester, <VideoSource>[const EngineSource.youtube()], language: 'ru');
    expect(await firstFrame(tester, c, _dubbed), isNotNull);
    final NativePlayer engine = c.videoController.player.platform! as NativePlayer;
    for (final String language in <String>['ru', 'de', originalAudio]) {
      c.audioLanguage = language;
      final PlaybackAudioTrack track = c.snapshot.activeAudio!;
      expect(track.language, language == originalAudio ? 'en-us' : language);
      final String address = await ZentroEngine.addressOf(track.file!);
      String heard = '';
      final Stopwatch w = Stopwatch()..start();
      while (heard != address && w.elapsed.inSeconds < 10) {
        await tester.pump(const Duration(milliseconds: 100));
        heard = await engine.getProperty('current-tracks/audio/external-filename');
      }
      expect(heard, address, reason: language);
      final Duration from = c.snapshot.position;
      expect(await until(tester, () => c.snapshot.position > from + const Duration(seconds: 1)), isTrue);
      _say('voice-over $language after ${w.elapsedMilliseconds} ms');
    }
    // Only the languages that were heard were loaded.
    final List<Map<String, Object?>> stats = await ZentroEngine.stats();
    final Set<String> sounds = <String>{for (final PlaybackAudioTrack t in c.snapshot.audioTracks) t.url};
    final int loaded = stats.where((Map<String, Object?> f) => sounds.contains(f['url']) && (f['loadedAhead']! as int) + (f['loadedPlaying']! as int) > 0).length;
    _say('sounds loaded: $loaded of ${sounds.length}');
    expect(loaded, 3);
    await close(tester, c);
  }, skip: skip('sources'));

  testWidgets('another source takes over', (WidgetTester tester) async {
    for (final VideoSource next in <VideoSource>[const EngineSource.invidious(), const ExplodeSource()]) {
      final PlaybackController c = await open(
        tester,
        const <VideoSource>[],
        manager: SourceManager(sources: <VideoSource>[_Dead(), next], headStart: const Duration(milliseconds: 1500)),
      );
      final int? first = await firstFrame(tester, c, _known);
      _say('without YouTube (Zentro), ${next.id}: first frame $first ms');
      expect(first, isNotNull);
      await close(tester, c);
    }
  }, skip: skip('sources'));

  testWidgets('how long it takes', (WidgetTester tester) async {
    try {
      await ZentroEngine.ask(const <String, Object?>{'do': 'warm'});
    } on Object catch (error) {
      _say('warm: $error');
    }
    final Map<String, List<int>> times = <String, List<int>>{};
    void add(String name, int? ms) => ms == null ? _say('$name FAILED') : times.putIfAbsent(name, () => <int>[]).add(ms);
    Future<int?> timed(Future<Object?> Function() what) async {
      final Stopwatch w = Stopwatch()..start();
      try {
        await what();
        return w.elapsedMilliseconds;
      } catch (error) {
        _say('$error');
        return null;
      }
    }

    for (final (int i, String id) in _videos.indexed) {
      add('description', await timed(() => ZentroEngine.ask(<String, Object?>{'do': 'video', 'provider': 'youtube', 'id': id})));
      // In turn, so that a warm server helps neither of them.
      final List<Future<void> Function()> ways = <Future<void> Function()>[
        () async => add('streams, engine', await timed(() => const EngineSource.youtube().resolve(id))),
        () async => add('streams, explode', await timed(() => const ExplodeSource().resolve(id))),
      ];
      for (final Future<void> Function() way in i.isEven ? ways : ways.reversed) {
        await way();
      }
    }
    for (final (int i, String id) in _videos.indexed) {
      final List<Future<void> Function()> ways = <Future<void> Function()>[
        () async {
          final PlaybackController c = await open(tester, <VideoSource>[const ExplodeSource()]);
          add('first frame, explode, 1080p', await firstFrame(tester, c, id));
          await close(tester, c);
        },
        () async {
          final PlaybackController c = await open(tester, <VideoSource>[const EngineSource.youtube()]);
          add('first frame, engine, 1080p', await firstFrame(tester, c, id));
          await close(tester, c);
        },
        () async {
          final SourceManager manager = SourceManager(sources: <VideoSource>[const EngineSource.youtube()]);
          final PlaybackController c = await open(tester, const <VideoSource>[], manager: manager);
          final Preloader preloader = Preloader(manager, enabled: () => true, maxLines: () => 1080, language: () => originalAudio);
          preloader.hint(id, after: Duration.zero);
          // As long as somebody looks at a cover before the click.
          await tester.pump(const Duration(seconds: _look));
          final PlaybackSourceResult? ready = manager.cached(id);
          if (ready == null) {
            _say('$id: not preloaded');
            await close(tester, c);
            return;
          }
          final int ahead = await _loaded(ready);
          add('first frame, preloaded, 1080p', await firstFrame(tester, c, id));
          final Map<String, Object?> picture = await _of(ready.startQuality(1080)!.url);
          _say('$id: ahead ${ahead ~/ 1024} KB, handed over ${(picture['servedFromHead']! as int) ~/ 1024} of ${(picture['loadedAhead']! as int) ~/ 1024} KB of the picture, twice ${picture['loadedTwice']}');
          expect(picture['loadedTwice'], 0);
          expect(picture['servedFromHead'], greaterThan(0));
          await close(tester, c);
        },
      ];
      for (int k = 0; k < ways.length; k++) {
        await ways[(i + k) % ways.length]();
      }
    }
    times.forEach((String name, List<int> all) => _say('$name: ${_numbers(all)}'));
    _say('memory ${ProcessInfo.currentRss ~/ 1048576} MB, most ${ProcessInfo.maxRss ~/ 1048576} MB');
  }, skip: skip('times'), timeout: const Timeout(Duration(minutes: 8)));
}

Future<Map<String, Object?>> _of(String url) async =>
    (await ZentroEngine.stats()).lastWhere((Map<String, Object?> f) => f['url'] == url, orElse: () => <String, Object?>{'servedFromHead': 0, 'loadedAhead': 0, 'loadedTwice': 0});

Future<int> _loaded(PlaybackSourceResult? result) async {
  if (result == null) return 0;
  final PlaybackQuality? quality = result.startQuality(1080);
  int sum = 0;
  for (final String? url in <String?>[quality?.url, result.trackBeside(quality, originalAudio)?.url]) {
    if (url != null) sum += (await _of(url))['loadedAhead']! as int;
  }
  return sum;
}
