import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/app/providers.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/features/transfer/transfer_files.dart';

import 'support/app_harness.dart';
import 'support/takeout_fixture.dart';

/// Answers the system file dialogs.
class _Files extends TransferFiles {
  String? next;
  Uint8List? saved;
  String? savedName;

  @override
  Future<ChosenFile?> pick({required String title, required String extension}) async =>
      next == null ? null : ChosenFile(next!);

  @override
  Future<bool> save({required String title, required String name, required Uint8List bytes}) async {
    saved = bytes;
    savedName = name;
    return true;
  }
}

Uint8List _archive() {
  final DateTime now = DateTime.now().toUtc();
  return takeoutZip(<String, Object>{
    // A Russian export: folders and files carry translated names.
    'Takeout/YouTube и YouTube Music/история/история просмотров.json': jsonEncode(<Object?>[
      for (int i = 0; i < 60; i++)
        watchJson(
          i,
          time: now.subtract(Duration(hours: i)),
          channel: i % 3,
          title: i.isEven ? 'Minecraft gameplay part $i' : 'Official music video $i',
          wrapper: 'Просмотрено видео "%"',
        ),
    ]),
    'Takeout/YouTube и YouTube Music/подписки/подписки.csv':
        'Идентификатор канала,URL канала,Название канала\n'
        '${chan(1)},http://www.youtube.com/channel/${chan(1)},Первый канал\n'
        '${chan(2)},http://www.youtube.com/channel/${chan(2)},Второй канал\n',
  });
}

void main() {
  setUpAll(AppHarness.loadFonts);
  final AppStrings ru = stringsForLocale('ru');

  testWidgets('a Takeout archive goes through the import page into the app', (WidgetTester tester) async {
    final _Files files = _Files();
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru'),
      overrides: <Override>[transferFilesProvider.overrideWithValue(files)],
    );
    await app.go('/settings');
    await app.go('/import-youtube');

    // Not an archive: said plainly, and the page stays usable.
    files.next = tempFile('broken.zip', utf8.encode('this is not a zip file at all, sorry'));
    await tester.tap(find.text(ru.chooseArchive));
    await app.waitFor(find.byIcon(Icons.error_outline_rounded));
    await app.shot('flow-import-error');
    expect((await tester.runAsync(db.videos.historyCount)), 0);

    files.next = tempFile('takeout.zip', _archive());
    await tester.tap(find.text(ru.chooseArchive));
    await app.waitFor(find.text(ru.foundInArchive));
    await app.shot('flow-import-preview');
    expect(find.text('Игры'), findsOneWidget);
    expect(find.text(ru.notInArchive), findsOneWidget, reason: 'there is no search history');
    expect((await tester.runAsync(db.videos.historyCount)), 0, reason: 'nothing before the button');

    await app.tap(find.widgetWithText(FilledButton, ru.importAction));
    await app.waitFor(find.text(ru.importDone));
    await app.shot('flow-import-done');
    expect(find.text('+60'), findsOneWidget);
    expect((await tester.runAsync(db.videos.historyCount)), 60);

    // Every screen already shows it, without a restart.
    await app.go('/home');
    expect(find.text(ru.forYou), findsOneWidget);
    await app.go('/interests');
    expect(find.text('Игры'), findsOneWidget);
    expect(find.text(ru.removeImported), findsOneWidget);
    await app.shot('flow-interests');
    expect(app.untranslated, isEmpty);
    await app.stop();
    await tester.runAsync(db.close);
  });

  testWidgets('a profile moves between two devices as a Zentro Code file', (WidgetTester tester) async {
    final _Files files = _Files();
    final AppDatabase first = (await tester.runAsync(AppHarness.openDatabase))!;
    await tester.runAsync(() async {
      final Video seen = FakeCatalog.make('seen', topic: 'music');
      await first.videos.recordWatchStart(seen);
      await first.videos.updateProgress('seen', const Duration(minutes: 12), seen.duration);
      await first.library.toggleLike(FakeCatalog.make('liked'));
      await first.library.subscribe(FakeCatalog.makeChannel('UCsub'));
      final LocalPlaylist p = await first.library.createPlaylist(name: 'Вечер');
      await first.library.addToPlaylist(p.id, FakeCatalog.make('liked'));
    });

    AppHarness app = await AppHarness.start(
      tester,
      database: first,
      settings: const AppSettings(languageCode: 'ru'),
      overrides: <Override>[transferFilesProvider.overrideWithValue(files)],
    );
    await app.go('/zentro-code');
    final Finder create = find.widgetWithText(FilledButton, ru.codeCreate);
    expect(tester.widget<FilledButton>(create).onPressed, isNull, reason: 'no password yet');
    await tester.enterText(find.byKey(const ValueKey<String>('code-password')), 'correct horse');
    await tester.enterText(find.byKey(const ValueKey<String>('code-password-repeat')), 'correct hors');
    await app.settle(1);
    expect(find.text(ru.passwordMismatch), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey<String>('code-password-repeat')), 'correct horse');
    await app.settle(1);
    await app.tap(create);
    await app.waitFor(find.text(ru.codeSaved));
    await app.shot('flow-code-saved');
    expect(files.savedName, endsWith('.zentro'));
    expect(utf8.decode(files.saved!, allowMalformed: true), isNot(contains('liked')));
    expect(app.untranslated, isEmpty);
    await app.stop();

    // The second device: another database with something of its own.
    final AppDatabase second = (await tester.runAsync(AppHarness.openDatabase))!;
    await tester.runAsync(() => second.library.toggleLike(FakeCatalog.make('own')));
    files.next = tempFile('profile.zentro', files.saved!);
    app = await AppHarness.start(
      tester,
      database: second,
      settings: const AppSettings(languageCode: 'ru'),
      overrides: <Override>[transferFilesProvider.overrideWithValue(files)],
    );
    await app.go('/zentro-code');
    await app.tap(find.text(ru.codeOpen));
    await tester.tap(find.widgetWithText(FilledButton, ru.codeOpen));
    await app.waitFor(find.text(ru.codeEnterPassword));
    await tester.enterText(find.byKey(const ValueKey<String>('open-password')), 'wrong password');
    await app.settle(1);
    await tester.tap(find.widgetWithText(FilledButton, ru.codeOpen));
    await app.waitFor(find.text(ru.codeErrPassword));
    await app.shot('flow-code-password');
    await tester.enterText(find.byKey(const ValueKey<String>('open-password')), 'correct horse');
    await app.settle(1);
    await tester.tap(find.widgetWithText(FilledButton, ru.codeOpen));
    await app.waitFor(find.text(ru.codeContents));
    await app.shot('flow-code-contents');

    // Replacing asks first, and "Cancel" changes nothing.
    await app.tap(find.text(ru.codeReplace));
    await app.tap(find.widgetWithText(FilledButton, ru.importAction));
    expect(find.text(ru.codeReplaceTitle), findsOneWidget);
    await app.shot('flow-code-replace');
    await app.tap(find.text(ru.cancel));
    expect(await tester.runAsync(second.library.likedVideoIds), <String>{'own'});

    await app.tap(find.text(ru.codeMerge));
    await app.tap(find.widgetWithText(FilledButton, ru.importAction));
    await app.waitFor(find.text(ru.codeDone));
    await app.shot('flow-code-done');
    expect(await tester.runAsync(second.library.likedVideoIds), <String>{'own', 'liked'});
    expect(await tester.runAsync(() => second.library.isSubscribed('UCsub')), isTrue);
    expect(await tester.runAsync(second.videos.historyCount), 0, reason: 'history was left out');
    expect((await tester.runAsync(second.interests.seeds))!.map((s) => s.key), contains('music'));
    await app.go('/library');
    await app.tap(find.widgetWithText(Tab, ru.playlists));
    expect(find.text('Вечер'), findsOneWidget);
    expect(app.untranslated, isEmpty);
    await app.stop();
    await tester.runAsync(first.close);
    await tester.runAsync(second.close);
  });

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
      if (e.path.contains('zentro_takeout_test')) {
        try {
          e.deleteSync(recursive: true);
        } on FileSystemException {
          // Still open in another test file.
        }
      }
    }
  });
}
