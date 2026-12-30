import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/app/providers.dart';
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

  testWidgets('likes are sorted after a yes, and a collection plays whole', (WidgetTester tester) async {
    final void Function() done = AppHarness.ignoreMissingPlugins();
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    await tester.runAsync(() async {
      for (final (int i, String topic) in <String>['music', 'music', 'music', 'gaming', 'gaming', 'x'].indexed) {
        await db.library.toggleLike(FakeCatalog.make('k$i', topic: topic).copyWith(title: 'Evening $i'));
      }
    });
    final ScriptedPlayer player = ScriptedPlayer();
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru', zettiSound: false),
      size: const Size(400, 900),
      overrides: <Override>[playbackControllerProvider.overrideWithValue(player)],
    );
    Future<List<LocalPlaylist>> own() async => <LocalPlaylist>[
      for (final LocalPlaylist p in (await tester.runAsync(db.library.playlists))!)
        if (!p.isSystem) p,
    ];

    await app.go('/library');
    await app.tap(find.text('Коллекции'));
    await app.tap(find.byKey(const ValueKey<String>('sort-offer')));
    await app.shot('stage3-sort');
    expect(find.text('Тема не ясна: 1'), findsOneWidget);
    expect(await own(), isEmpty, reason: 'nothing happens before a yes');
    await app.tap(find.widgetWithText(CheckboxListTile, 'Игры'));
    await app.tap(find.byKey(const ValueKey<String>('sort-agree')));
    expect(<String>[for (final LocalPlaylist p in await own()) p.name], <String>['Музыка']);
    await app.shot('stage3-collections');

    await app.tap(find.text('Музыка'));
    await app.shot('stage3-collection');
    await tester.drag(find.byIcon(Icons.drag_handle_rounded).last, const Offset(0, -300));
    await app.settle();
    final String id = (await own()).single.id;
    final List<String> order = <String>[
      for (final Video v in (await tester.runAsync(() => db.library.playlistItems(id)))!) v.id,
    ];
    expect(order, hasLength(3));
    await app.tap(find.byKey(const ValueKey<String>('play-all')));
    final PlayQueue queue = app.container.read(playQueueProvider);
    expect(player.videoId, order.first);
    expect(<String>[for (final Video v in queue.items) v.id], order.skip(1).toList());
    expect(player.loads, hasLength(1), reason: 'the page does not start it a second time');

    await app.stop();
    await tester.runAsync(db.close);
    done();
  });
}
