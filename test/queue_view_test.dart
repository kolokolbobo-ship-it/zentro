import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/play_queue.dart';
import 'package:zentro/playback/player_view.dart';

import 'support/app_harness.dart';
import 'support/scripted_player.dart';

void main() {
  setUpAll(AppHarness.loadFonts);
  setUp(() => PlayerView.testPicture = const SizedBox.expand());
  tearDown(() => PlayerView.testPicture = null);

  testWidgets('from the menu to the next video, on the same page', (WidgetTester tester) async {
    final void Function() done = AppHarness.ignoreMissingPlugins();
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final ScriptedPlayer player = ScriptedPlayer();
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru', zettiSound: false),
      size: const Size(400, 1700),
      overrides: <Override>[playbackControllerProvider.overrideWithValue(player)],
    );
    final PlayQueue queue = app.container.read(playQueueProvider);
    List<String> ids() => <String>[for (final Video v in queue.items) v.id];
    unawaited(app.container.read(routerProvider).push('/watch/v1'));
    await app.settle();

    await app.tap(find.byTooltip('Ещё').hitTestable());
    await app.shot('stage2-menu');
    await app.tap(find.text('Смотреть следующим'));
    expect(ids(), hasLength(1));
    expect(find.text('Добавлено в очередь'), findsOneWidget);
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Добавлено в очередь'), findsNothing, reason: 'it goes away by itself');
    await tester.runAsync(
      () => queue.addAll(<Video>[for (final String id in <String>['q1', 'q2', 'q3']) FakeCatalog.make(id)]),
    );
    // The menu was opened further down the page.
    await tester.scrollUntilVisible(find.text('Дальше'), -200, scrollable: find.byType(Scrollable).last);
    await app.settle();
    await app.shot('stage2-queue');

    final String first = ids().first;
    await tester.ensureVisible(find.byIcon(Icons.drag_handle_rounded).last);
    await tester.pump();
    final Offset handle = tester.getCenter(find.byIcon(Icons.drag_handle_rounded).last);
    final TestGesture finger = await tester.startGesture(handle);
    for (int i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await app.settle();
    expect(ids().first, 'q3');
    expect(ids(), contains(first));

    player.end();
    await app.settle();
    expect(player.videoId, 'q3');
    expect(find.textContaining('number q3'), findsWidgets, reason: 'the page shows the video that plays');
    expect(app.container.read(routerProvider).state.uri.path, '/watch/v1');

    await tester.ensureVisible(find.byKey(const ValueKey<String>('queue-clear')));
    await app.tap(find.byKey(const ValueKey<String>('queue-clear')));
    expect(queue.isEmpty, isTrue);
    await app.tap(find.text('Отменить'));
    expect(ids(), hasLength(3));

    app.container.read(routerProvider).pop();
    await app.settle();
    await app.tap(find.byTooltip('Следующее видео'));
    expect(ids(), hasLength(2));
    await app.go('/library');
    await app.tap(find.byKey(const ValueKey<String>('open-queue')));
    expect(find.text('Дальше'), findsOneWidget);
    await app.shot('stage2-sheet');

    await app.stop();
    await tester.runAsync(db.close);
    done();
  });
}
