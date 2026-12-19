import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/design/zetti_mascot.dart';
import 'package:zentro/features/video/zetti_loading_overlay.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';

PlaybackSnapshot _snapshot(PlaybackStatus status) {
  return PlaybackSnapshot(
    status: status,
    videoId: 'abc123',
    position: Duration.zero,
    duration: Duration.zero,
    buffered: Duration.zero,
    volume: 100,
    muted: false,
    rate: 1,
    isLive: false,
    qualities: const <PlaybackQuality>[],
    selectedQualityId: null,
    audioTracks: const <PlaybackAudioTrack>[],
    selectedSubtitleId: null,
    subtitles: const <PlaybackSubtitle>[],
    fit: PlayerFit.contain,
  );
}

Widget _host(PlaybackSnapshot snapshot) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(400, 700)),
      child: Center(
        child: SizedBox(
          width: 400,
          height: 700,
          child: ZettiLoadingOverlay(snapshot: snapshot, soundEnabled: false),
        ),
      ),
    ),
  );
}

void main() {
  test('seasonal hat follows the local calendar month', () {
    expect(zettiSeasonForDate(DateTime(2026, 3, 1)), ZettiSeason.cap);
    expect(zettiSeasonForDate(DateTime(2026, 8, 31)), ZettiSeason.cap);
    expect(zettiSeasonForDate(DateTime(2026, 9, 1)), ZettiSeason.beanie);
    expect(zettiSeasonForDate(DateTime(2026, 1, 15)), ZettiSeason.beanie);
    expect(zettiSeasonForDate(DateTime(2026, 12, 24)), ZettiSeason.beanie);
  });

  testWidgets('mascot paints in dance and football modes without errors', (WidgetTester tester) async {
    for (final ZettiMode mode in ZettiMode.values) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: ZettiMascot(mode: mode, size: 180)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'mode=$mode');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('mascot renders seasonal 3D asset and reducedMotion without errors', (WidgetTester tester) async {
    for (final ZettiSeason season in ZettiSeason.values) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: ZettiMascot(
              mode: ZettiMode.idle,
              season: season,
              size: 180,
              reducedMotion: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'season=$season');
      final Image image = tester.widgetList<Image>(find.byType(Image)).first;
      final AssetImage provider = image.image as AssetImage;
      expect(
        provider.assetName,
        season == ZettiSeason.cap ? zettiCapAsset : zettiBeanieAsset,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('overlay appears while loading and leaves after ready', (WidgetTester tester) async {
    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.loading)));
    await tester.pump();
    expect(find.byType(ZettiMascot), findsOneWidget);

    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.playing)));
    await tester.pump(const Duration(milliseconds: 300));
    // Excited celebration is still on screen right after the first frame.
    expect(find.byType(ZettiMascot), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byType(ZettiMascot), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('overlay escalates to angry after a long wait', (WidgetTester tester) async {
    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.loading)));
    await tester.pump();
    expect(find.byType(ZettiMascot), findsOneWidget);

    await tester.pump(const Duration(seconds: 13));
    final ZettiMascot mascot = tester.widget<ZettiMascot>(find.byType(ZettiMascot));
    expect(mascot.mode, ZettiMode.angry);

    // Anger happens against the player's right edge, not in mid-air.
    final AnimatedAlign align = tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));
    expect(align.alignment, Alignment.bottomRight);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('overlay restarts cleanly for a new load after a successful one', (WidgetTester tester) async {
    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.loading)));
    await tester.pump();
    expect(find.byType(ZettiMascot), findsOneWidget);

    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.playing)));
    await tester.pump(const Duration(milliseconds: 1400));
    expect(find.byType(ZettiMascot), findsNothing);

    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.loading)));
    await tester.pump();
    expect(find.byType(ZettiMascot), findsOneWidget);
    expect(
      tester.widget<ZettiMascot>(find.byType(ZettiMascot)).mode,
      isNot(ZettiMode.sad),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('mascot keeps animating past the old 16 s controller loop', (WidgetTester tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: ZettiMascot(mode: ZettiMode.dance, size: 180)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 17));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('overlay shows a sad reaction on error, then goes away', (WidgetTester tester) async {
    await tester.pumpWidget(_host(_snapshot(PlaybackStatus.loading)));
    await tester.pump();
    expect(find.byType(ZettiMascot), findsOneWidget);

    final PlaybackSnapshot error = PlaybackSnapshot(
      status: PlaybackStatus.error,
      videoId: 'abc123',
      position: Duration.zero,
      duration: Duration.zero,
      buffered: Duration.zero,
      volume: 100,
      muted: false,
      rate: 1,
      isLive: false,
      qualities: const <PlaybackQuality>[],
      selectedQualityId: null,
      audioTracks: const <PlaybackAudioTrack>[],
      selectedSubtitleId: null,
      subtitles: const <PlaybackSubtitle>[],
      fit: PlayerFit.contain,
      error: PlaybackError.failed,
    );
    await tester.pumpWidget(_host(error));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ZettiMascot), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.byType(ZettiMascot), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
