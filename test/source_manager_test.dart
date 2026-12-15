import 'package:flutter_test/flutter_test.dart';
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
  });

  @override
  final String id;

  @override
  final String label;

  final bool supported;

  final String? failure;
  final Duration delay;
  int calls = 0;

  @override
  bool get supportedOnCurrentPlatform => supported;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false}) async {
    calls++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (failure != null) throw PlaybackSourceException(failure!);
    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: 'https://example.invalid/$id/$videoId',
      qualities: <PlaybackQuality>[
        PlaybackQuality(
          id: '360-muxed',
          label: '360p',
          height: 360,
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
    final _FakeSource second = _FakeSource(id: 'second', label: 'Second');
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
}
