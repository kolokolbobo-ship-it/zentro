import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/playback/player_view.dart';

import 'support/app_harness.dart';
import 'support/scripted_player.dart';

void main() {
  setUpAll(AppHarness.loadFonts);
  setUp(() => PlayerView.testPicture = const SizedBox.expand());
  tearDown(() => PlayerView.testPicture = null);

  testWidgets('speed and sleep timer on the watch page, as in the video', (WidgetTester tester) async {
    final void Function() done = AppHarness.ignoreMissingPlugins();
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final ScriptedPlayer player = ScriptedPlayer();
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru', zettiSound: false),
      size: const Size(400, 1600),
      overrides: <Override>[playbackControllerProvider.overrideWithValue(player)],
    );
    unawaited(app.container.read(routerProvider).push('/watch/v1'));
    await app.settle();

    await tester.ensureVisible(find.byKey(const ValueKey<String>('speed-slider')));
    await tester.pump();
    await tester.drag(find.byKey(const ValueKey<String>('speed-slider')), const Offset(60, 0));
    await app.settle();
    expect(player.rate, greaterThan(1.2));
    expect(find.text('Запомнили для этого канала'), findsOneWidget);
    await app.shot('stage1-speed');

    await app.tap(find.byKey(const ValueKey<String>('speed-forget')));
    expect(player.rate, 1);
    expect(find.text('Запомнили для этого канала'), findsNothing);

    await app.tap(find.text('30 мин'));
    expect(app.container.read(sleepTimerProvider).remaining! > const Duration(minutes: 29), isTrue);
    await app.shot('stage1-sleep');
    await app.tap(find.text('Ещё 15 мин'));
    expect(app.container.read(sleepTimerProvider).remaining! > const Duration(minutes: 44), isTrue);
    await app.tap(find.text('Выключить'));
    expect(app.container.read(sleepTimerProvider).isActive, isFalse);

    // Holding a finger on the picture: 2x and back, whatever was chosen.
    final Finder picture = find.byType(PlayerView);
    await tester.scrollUntilVisible(picture, -200, scrollable: find.byType(Scrollable).last);
    await app.settle();
    final TestGesture finger = await tester.startGesture(tester.getCenter(picture));
    await tester.pump(const Duration(milliseconds: 700));
    expect((player.boosted, player.snapshot.playingRate), (true, 2));
    expect(find.text('2×'), findsOneWidget);
    await finger.up();
    await tester.pump();
    expect((player.boosted, player.snapshot.playingRate), (false, 1));

    // The old gesture still works.
    player.at(const Duration(minutes: 1));
    final Offset right = tester.getRect(picture).centerRight - const Offset(40, 0);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 80));
    expect(player.position, const Duration(minutes: 1, seconds: 10));

    app.container.read(routerProvider).pop();
    await app.settle();
    await app.stop();
    done();
    await tester.runAsync(db.close);
  });
}
