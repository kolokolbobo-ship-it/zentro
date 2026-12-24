import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/app/providers.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/youtube/models.dart';

import 'support/app_harness.dart';

void main() {
  setUpAll(AppHarness.loadFonts);

  testWidgets('the language changes at once, on the open screen', (WidgetTester tester) async {
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final AppHarness app = await AppHarness.start(tester, database: db);
    await app.go('/settings');
    expect(find.text('Appearance'), findsOneWidget);
    await tester.runAsync(
      () => app.container.read(settingsControllerProvider.notifier).setLanguage('de'),
    );
    await app.settle();
    expect(find.text(stringsForLocale('de').appearance), findsOneWidget);
    expect(find.text('Appearance'), findsNothing);
    expect(app.untranslated, isEmpty);
    await app.stop();
    await tester.runAsync(db.close);
  });

  testWidgets('a playlist can be made, filled, renamed and deleted', (WidgetTester tester) async {
    final AppStrings en = stringsForLocale('en');
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final AppHarness app = await AppHarness.start(tester, database: db);
    await app.go('/watch/abc');
    await app.tap(find.text(en.saveToPlaylist));
    await app.tap(find.text(en.newPlaylist));
    await tester.enterText(find.byType(TextField), 'Trip');
    await app.settle(1);
    await app.tap(find.widgetWithText(FilledButton, en.save));
    expect(
      tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Trip')).value,
      isTrue,
    );
    final String id = (await tester.runAsync(db.library.playlists))!
        .firstWhere((LocalPlaylist p) => !p.isSystem)
        .id;
    await app.go('/my-playlist/$id');
    expect(find.textContaining('number abc'), findsOneWidget);
    await app.tap(find.byTooltip(en.rename));
    await tester.enterText(find.byType(TextField), 'Road trip');
    await app.settle(1);
    await app.tap(find.widgetWithText(FilledButton, en.save));
    expect(find.text('Road trip'), findsOneWidget);
    await app.tap(find.byTooltip(en.delete));
    await app.tap(find.widgetWithText(FilledButton, en.delete));
    expect(await tester.runAsync(() => db.library.playlist(id)), isNull);
    expect(app.untranslated, isEmpty);
    await app.stop();
    await tester.runAsync(db.close);
  });

  tearDownAll(() {
    for (final FileSystemEntity e in Directory.systemTemp.listSync()) {
      if (e.path.contains('zentro_app_test')) {
        try {
          e.deleteSync(recursive: true);
        } on FileSystemException {
          // Still open in another test file.
        }
      }
    }
  });
}
