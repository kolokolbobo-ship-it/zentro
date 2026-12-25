import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/source_manager.dart';
import 'package:zentro/playback/sources/video_source.dart';

class _FakeSource implements VideoSource {
  _FakeSource({
    required this.id,
    required this.label,
    this.failure,
    this.delay = Duration.zero,
    this.supported = true,
    this.height = 720,
  });

  @override
  final String id;

  @override
  final String label;

  final bool supported;
  final int height;

  final String? failure;
  final Duration delay;
  int calls = 0;
  bool cancelledSeen = false;
  final List<RequestCanceller?> seenCancellers = <RequestCanceller?>[];

  @override
  bool get supportedOnCurrentPlatform => supported;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    calls++;
    seenCancellers.add(canceller);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (canceller?.isCancelled ?? false) {
      cancelledSeen = true;
      throw PlaybackSourceException('cancelled');
    }
    if (failure != null) throw PlaybackSourceException(failure!);
    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: 'https://example.invalid/$id/$videoId',
      qualities: <PlaybackQuality>[
        PlaybackQuality(
          id: '$height-muxed',
          label: '${height}p',
          height: height,
          url: 'https://example.invalid/$id/$videoId/360',
          hasAudio: true,
        ),
      ],
    );
  }
}

void main() {
  test('falls back to the next source when the primary fails', () async {
    final _FakeSource primary = _FakeSource(id: 'primary', label: 'Primary', failure: 'boom');
    final _FakeSource fallback = _FakeSource(id: 'fallback', label: 'Fallback');
    final SourceManager manager = SourceManager(
      sources: <VideoSource>[primary, fallback],
      attemptTimeout: const Duration(seconds: 2),
    );

    final PlaybackSourceResult result = await manager.resolve('abc');

    expect(result.sourceId, 'fallback');
    expect(primary.calls, 1);
    expect(fallback.calls, 1);
  });

  test('skips sources marked unsupported on the current platform', () async {
    final _FakeSource androidOnly = _FakeSource(id: 'newpipe', label: 'NewPipe', supported: false);
    final _FakeSource fallback = _FakeSource(id: 'fallback', label: 'Fallback');
    final SourceManager manager = SourceManager(sources: <VideoSource>[androidOnly, fallback]);

    final PlaybackSourceResult result = await manager.resolve('abc');

    expect(result.sourceId, 'fallback');
    expect(androidOnly.calls, 0);
  });

  test('reports every failed attempt instead of a silent failure', () async {
    final SourceManager manager = SourceManager(
      sources: <VideoSource>[
        _FakeSource(id: 'a', label: 'Source A', failure: 'no streams'),
        _FakeSource(id: 'b', label: 'Source B', failure: 'timeout'),
      ],
    );

    await expectLater(
      manager.resolve('abc'),
      throwsA(
        isA<PlaybackException>()
            .having((PlaybackException e) => e.attempts.length, 'attempts', 2)
            .having((PlaybackException e) => e.detail, 'detail', contains('Source B: timeout')),
      ),
    );
  });

  test('caches a resolved result and shares concurrent requests', () async {
    final _FakeSource slow = _FakeSource(
      id: 'slow',
      label: 'Slow',
      delay: const Duration(milliseconds: 40),
    );
    final SourceManager manager = SourceManager(sources: <VideoSource>[slow]);

    final List<PlaybackSourceResult> results = await Future.wait(<Future<PlaybackSourceResult>>[
      manager.resolve('abc'),
      manager.resolve('abc'),
    ]);
    final PlaybackSourceResult cached = await manager.resolve('abc');

    expect(results[0].videoUrl, results[1].videoUrl);
    expect(cached.sourceId, 'slow');
    expect(slow.calls, 1);
  });

  test('a source is skipped while cooling down after a failure', () async {
    final _FakeSource broken = _FakeSource(id: 'broken', label: 'Broken', failure: 'down');
    final _FakeSource healthy = _FakeSource(id: 'healthy', label: 'Healthy');
    final SourceManager manager = SourceManager(
      sources: <VideoSource>[broken, healthy],
      failureCooldown: const Duration(minutes: 5),
    );

    await manager.resolve('one');
    final PlaybackSourceResult second = await manager.resolve('two');

    expect(second.sourceId, 'healthy');
    expect(broken.calls, 1);
    expect(manager.isCoolingDown('broken'), isTrue);
  });

  test('an engine failure on a cached source forces another source next time', () async {
    final _FakeSource first = _FakeSource(id: 'first', label: 'First');
    final _FakeSource second = _FakeSource(id: 'second', label: 'Second', delay: const Duration(milliseconds: 60));
    final SourceManager manager = SourceManager(sources: <VideoSource>[first, second]);

    final PlaybackSourceResult result = await manager.resolve('abc');
    expect(result.sourceId, 'first');

    manager.reportEngineFailure('first');
    expect(manager.cached('abc'), isNull);

    final PlaybackSourceResult retried = await manager.resolve('abc');
    expect(retried.sourceId, 'second');
  });

  test('a cooling source is still tried when every other source fails', () async {
    final _FakeSource broken = _FakeSource(id: 'broken', label: 'Broken', failure: 'down');
    final _FakeSource cooling = _FakeSource(id: 'cooling', label: 'Cooling');
    final SourceManager manager = SourceManager(
      sources: <VideoSource>[broken, cooling],
      failureCooldown: const Duration(minutes: 5),
    );

    manager.reportEngineFailure('cooling');
    expect(manager.isCoolingDown('cooling'), isTrue);

    final PlaybackSourceResult fallback = await manager.resolve('abc');

    expect(fallback.sourceId, 'cooling');
    expect(cooling.calls, 1);
    expect(broken.calls, 1);
  });

  test('rejects an empty video id without touching the sources', () async {
    final _FakeSource source = _FakeSource(id: 'a', label: 'A');
    final SourceManager manager = SourceManager(sources: <VideoSource>[source]);

    await expectLater(manager.resolve('  '), throwsA(isA<PlaybackException>()));
    expect(source.calls, 0);
  });

  test('first success wins and the slow loser is cancelled', () async {
    final _FakeSource slow = _FakeSource(id: 'slow', label: 'Slow', delay: const Duration(milliseconds: 300));
    final _FakeSource fast = _FakeSource(id: 'fast', label: 'Fast', delay: const Duration(milliseconds: 10));
    final SourceManager manager = SourceManager(sources: <VideoSource>[slow, fast]);

    final PlaybackSourceResult result = await manager.resolve('abc');

    expect(result.sourceId, 'fast');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(slow.cancelledSeen, isTrue);
  });

  test('a small picture alone waits for a better source, but not for long', () async {
    Future<String> winner(Duration delay, {String? failure}) async {
      final SourceManager manager = SourceManager(
        betterWithin: const Duration(milliseconds: 200),
        sources: <VideoSource>[
          _FakeSource(id: 'small', label: 'Small', height: 360),
          _FakeSource(id: 'full', label: 'Full', delay: delay, failure: failure),
        ],
      );
      return (await manager.resolve('abc')).sourceId;
    }

    expect(await winner(const Duration(milliseconds: 50)), 'full');
    expect(await winner(const Duration(seconds: 1)), 'small');
    expect(await winner(const Duration(milliseconds: 50), failure: 'down'), 'small');
  });

  test('a server that always starts from the beginning is not used', () async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((HttpRequest request) {
      final String range = request.headers.value('range') ?? '';
      final HttpResponse out = request.response;
      // "/closed" honours only a range with an end, as a Piped proxy does.
      final bool partial = request.uri.path == '/good' || (request.uri.path == '/closed' && !range.endsWith('-'));
      out.statusCode = request.uri.path == '/gone' ? 403 : (partial ? 206 : 200);
      out.add(List<int>.filled(1024, 0));
      unawaited(out.close());
    });
    final String base = 'http://127.0.0.1:${server.port}';

    expect(await SourceManager.servesFromMiddle('$base/good'), isTrue);
    expect(await SourceManager.servesFromMiddle('$base/closed'), isFalse);
    expect(await SourceManager.servesFromMiddle('$base/gone'), isFalse);
  });

  test('a rejected stream URL falls through to the next source', () async {
    final _FakeSource first = _FakeSource(id: 'first', label: 'First');
    final _FakeSource second = _FakeSource(id: 'second', label: 'Second', delay: const Duration(milliseconds: 30));
    final SourceManager manager = SourceManager(
      sources: <VideoSource>[first, second],
      urlProbe: (String url) => Future<bool>.value(!url.contains('/first/')),
    );

    final PlaybackSourceResult result = await manager.resolve('abc');

    expect(result.sourceId, 'second');
  });

  test('starting another video cancels the previous in-flight resolve', () async {
    final _FakeSource slow = _FakeSource(id: 'slow', label: 'Slow', delay: const Duration(milliseconds: 200));
    final SourceManager manager = SourceManager(sources: <VideoSource>[slow]);

    final Future<PlaybackSourceResult> first = manager.resolve('one');
    final Future<PlaybackSourceResult> second = manager.resolve('two');

    await expectLater(first, throwsA(isA<PlaybackException>()));
    final PlaybackSourceResult secondResult = await second;
    expect(secondResult.videoUrl, contains('/two'));
    expect(slow.seenCancellers.first?.isCancelled, isTrue);
  });

  test('the others are not asked while the first one answers in time', () async {
    final _FakeSource first = _FakeSource(id: 'first', label: 'First', delay: const Duration(milliseconds: 20));
    final _FakeSource second = _FakeSource(id: 'second', label: 'Second');
    final SourceManager manager = SourceManager(sources: <VideoSource>[first, second], headStart: const Duration(milliseconds: 200));
    expect((await manager.resolve('abc')).sourceId, 'first');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(second.calls, 0);
  });

  test('a first source that is slow or fails does not hold up the others', () async {
    for (final _FakeSource first in <_FakeSource>[
      _FakeSource(id: 'first', label: 'First', failure: 'down'),
      _FakeSource(id: 'first', label: 'First', delay: const Duration(seconds: 3)),
    ]) {
      final SourceManager manager = SourceManager(
        sources: <VideoSource>[first, _FakeSource(id: 'second', label: 'Second')],
        headStart: Duration(milliseconds: first.failure == null ? 50 : 2000),
      );
      final Stopwatch clock = Stopwatch()..start();
      expect((await manager.resolve('abc')).sourceId, 'second');
      expect(clock.elapsedMilliseconds, lessThan(1000));
    }
  });

  test('a video of PeerTube is asked of PeerTube alone, and no other of it', () async {
    final _FakeSource peertube = _FakeSource(id: 'peertube', label: 'PeerTube');
    final _FakeSource youtube = _FakeSource(id: 'youtube', label: 'YouTube');
    final SourceManager manager = SourceManager(sources: <VideoSource>[youtube, peertube]);
    expect((await manager.resolve('pt-8B5QmoLSS3mWJ4fmZZu3Ye-dmlkZW8uYmxlbmRlci5vcmc')).sourceId, 'peertube');
    expect((await manager.resolve('aqz-KE-bpKQ')).sourceId, 'youtube');
    // Eleven signs that only begin the same way.
    expect((await manager.resolve('pt-KE-bpKQ1')).sourceId, 'youtube');
    expect((youtube.calls, peertube.calls), (2, 1));
  });

  test('a source that was switched off takes no part', () async {
    final _FakeSource piped = _FakeSource(id: 'piped', label: 'Piped');
    final SourceManager manager = SourceManager(sources: <VideoSource>[piped]);
    await expectLater(manager.resolve('abc'), throwsA(isA<PlaybackException>()));
    manager.disabled = const <String>{};
    expect((await manager.resolve('abc')).sourceId, 'piped');
  });

  test('a search ahead of time ends when nobody waits for it, and never one that somebody does', () async {
    const Duration delay = Duration(milliseconds: 60);
    final _FakeSource source = _FakeSource(id: 'a', label: 'A', delay: delay);
    final SourceManager manager = SourceManager(sources: <VideoSource>[source]);

    final Future<PlaybackSourceResult> dropped = manager.resolve('one', ahead: true);
    final Future<void> refused = expectLater(dropped, throwsA(isA<PlaybackException>()));
    manager.cancelAhead();
    // Asked for at once after that, it is a search of its own.
    expect((await manager.resolve('one')).sourceId, 'a');
    await refused;
    expect(source.calls, 2);

    final Future<PlaybackSourceResult> ahead = manager.resolve('two', ahead: true);
    final Future<PlaybackSourceResult> opened = manager.resolve('two');
    manager.cancelAhead();
    expect((await ahead).videoUrl, (await opened).videoUrl);
    expect(source.calls, 3, reason: 'both share one search');

    final Future<PlaybackSourceResult> playing = manager.resolve('three');
    manager.resolve('four', ahead: true).ignore();
    expect((await playing).videoUrl, contains('three'));
  });

  test('a video opens in Full HD at most, unless the settings ask for more', () {
    PlaybackQuality q(int width, int height, [int fps = 30]) =>
        PlaybackQuality(id: '$height-$fps', label: '', height: height, width: width, fps: fps, url: 'https://x.invalid', hasAudio: true);
    PlaybackSourceResult r(List<PlaybackQuality> qualities) =>
        PlaybackSourceResult(sourceId: 'a', sourceLabel: 'A', videoUrl: '', qualities: qualities);
    final PlaybackSourceResult wide = r(<PlaybackQuality>[q(3840, 2160), q(1920, 1080), q(1920, 1080, 60), q(640, 360)]);
    expect(wide.startQuality(1080)!.id, '1080-60');
    expect(wide.startQuality(null)!.id, '2160-30');
    expect(r(<PlaybackQuality>[q(1080, 1920), q(720, 1280)]).startQuality(1080)!.height, 1920);
    expect(r(<PlaybackQuality>[q(3840, 2160), q(2560, 1440)]).startQuality(1080)!.height, 1440);
    expect(r(const <PlaybackQuality>[]).startQuality(1080), isNull);
  });
}
