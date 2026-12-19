import 'package:flutter/foundation.dart' show FlutterExceptionHandler;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/core/constants.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';

import 'app_harness.dart';

/// Opens every screen in every language at the smallest phone and desktop
/// sizes, and with large text, and fails on any overflow or exception.
void tourScreens(String name, Size size, {double scale = 1}) {
  setUpAll(AppHarness.loadFonts);

  Future<void> fill(AppDatabase db) async {
    for (int i = 0; i < 4; i++) {
      final Video video = FakeCatalog.make('v$i', topic: 'music');
      await db.videos.recordWatchStart(video);
      await db.videos.updateProgress(video.id, const Duration(minutes: 5), video.duration);
      await db.library.toggleLike(video);
      await db.library.subscribe(FakeCatalog.makeChannel('UC$i'));
    }
    final LocalPlaylist playlist = await db.library.createPlaylist(
      name: 'My playlist with a really long name that has to wrap somewhere',
    );
    await db.library.addToPlaylist(playlist.id, FakeCatalog.make('v1'));
    await db.library.blockCategory('news', '');
    await db.library.dismissVideo('gone');
  }

  for (final String language in supportedLanguages.keys) {
    testWidgets('$name $language', (WidgetTester tester) async {
      final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
      await tester.runAsync(() => fill(db));
      final String playlistId = (await tester.runAsync(db.library.playlists))!
          .firstWhere((LocalPlaylist p) => !p.isSystem)
          .id;

      final List<String> problems = <String>[];
      String place = 'start';
      final FlutterExceptionHandler? before = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails d) {
        final String text = d.exceptionAsString().split('\n').first;
        // Plugins do not exist in a widget test.
        if (text.contains('MissingPlugin')) return;
        problems.add('$place: $text');
      };

      final AppHarness app = await AppHarness.start(
        tester,
        database: db,
        settings: AppSettings(
          languageCode: language,
          theme: language == 'en' ? ThemePreference.light : ThemePreference.dark,
        ),
        size: size,
        textScale: scale,
      );
      final AppStrings strings = stringsForLocale(language);
      Future<void> visit(String label, String location) async {
        place = label;
        await app.go(location);
        await app.shot('$name-$language-$label');
      }

      await visit('home', '/home');
      await visit('search', '/search');
      await tester.enterText(find.byType(TextField).first, 'cats');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await app.settle();
      for (final String kind in <String>[strings.channels, strings.playlists, strings.videos]) {
        place = 'search $kind';
        await app.tap(find.widgetWithText(ChoiceChip, kind));
      }
      await app.shot('$name-$language-results');
      await visit('library', '/library');
      for (final (int i, String tab) in <String>[
        strings.history,
        strings.liked,
        strings.playlists,
        strings.subscriptions,
        strings.downloaded,
      ].indexed) {
        place = 'library $tab';
        await app.tap(find.widgetWithText(Tab, tab));
        await app.shot('$name-$language-library$i');
      }
      await visit('settings', '/settings');
      place = 'settings scroll';
      for (int i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView).hitTestable().first, const Offset(0, -400));
        await tester.pump(const Duration(milliseconds: 100));
        if (i.isEven) await app.shot('$name-$language-settings$i');
      }
      await visit('interests', '/interests');
      await visit('channel', '/channel/UC1');
      for (final String tab in <String>[strings.popular, strings.playlists]) {
        place = 'channel $tab';
        await app.tap(find.text(tab));
      }
      await visit('watch', '/watch/v1');
      await visit('playlist', '/playlist/PL1');
      await visit('my-playlist', '/my-playlist/$playlistId');
      await visit('import', '/import-youtube');
      await visit('code', '/zentro-code');
      place = 'code open';
      await app.tap(find.text(strings.codeOpen));
      await app.shot('$name-$language-code-open');
      await visit('lost', '/no/such/page');

      FlutterError.onError = before;
      await app.stop();
      await tester.runAsync(db.close);
      expect(problems, isEmpty);
      expect(app.untranslated, isEmpty);
    });
  }
}
