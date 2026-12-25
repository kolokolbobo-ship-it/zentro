import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/features/settings/servers_dialog.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/preloader.dart';
import 'package:zentro/playback/source_manager.dart';
import 'package:zentro/playback/sources/video_source.dart';

/// Takes a while to answer and notes who was given up.
class _Slow implements VideoSource {
  final List<String> asked = <String>[];
  final List<String> cancelled = <String>[];

  @override
  String get id => 'slow';
  @override
  String get label => 'slow';
  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    asked.add(videoId);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (canceller?.isCancelled ?? false) {
      cancelled.add(videoId);
      throw PlaybackSourceException('cancelled');
    }
    return PlaybackSourceResult(sourceId: id, sourceLabel: label, videoUrl: 'https://a.invalid/$videoId');
  }
}

void main() {
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  test('only the video somebody stays at is prepared, and the player gets it', () async {
    final _Slow source = _Slow();
    final SourceManager manager = SourceManager(sources: <VideoSource>[source], probeUrls: false);
    bool enabled = true;
    final Preloader preloader = Preloader(manager, enabled: () => enabled, maxLines: () => 1080, language: () => originalAudio);

    // On the way across the page.
    for (final String id in <String>['a', 'b', 'c']) {
      preloader.hint(id, after: const Duration(milliseconds: 60));
      await wait(10);
    }
    await wait(250);
    expect(source.asked, <String>['c']);
    await manager.resolve('c');
    expect(source.asked, <String>['c'], reason: 'the answer is kept for the player');

    // Left while it is being asked.
    preloader.hint('d', after: Duration.zero);
    await wait(30);
    preloader.stop();
    await wait(150);
    expect(source.cancelled, <String>['d']);

    // Opened while it is being asked: the same request goes on.
    preloader.hint('e', after: Duration.zero);
    await wait(30);
    final Future<PlaybackSourceResult> opened = manager.resolve('e');
    preloader.stop();
    expect((await opened).videoUrl, 'https://a.invalid/e');
    expect(source.asked.where((String id) => id == 'e'), hasLength(1));

    enabled = false;
    preloader.hint('f', after: Duration.zero);
    await wait(50);
    expect(source.asked, isNot(contains('f')));
  });

  testWidgets('only plain https servers are taken', (WidgetTester tester) async {
    List<String>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async => saved = await showDialog<List<String>>(
              context: context,
              builder: (_) => const ServersDialog(servers: <String>['https://one.example']),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final String wrong in <String>['http://a.example', 'https://u:p@a.example', 'file:///c:/x', 'https://a.example/path', 'words']) {
      await tester.enterText(find.byType(TextField), wrong);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(find.byType(ServersDialog), findsOneWidget, reason: wrong);
    }
    await tester.enterText(find.byType(TextField), 'https://a.example/\n\nhttps://b.example\nhttps://a.example');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved, <String>['https://a.example', 'https://b.example']);
  });
}
