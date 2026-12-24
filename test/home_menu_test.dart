import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/features/library/library_screen.dart';
import 'package:zentro/features/video/video_screen.dart';

import 'support/app_harness.dart';

/// The banner of the home page and the menu beside it.
void main() {
  setUpAll(AppHarness.loadFonts);
  final AppStrings ru = stringsForLocale('ru');

  Future<(AppHarness, AppDatabase)> launch(WidgetTester tester, {Size size = const Size(1440, 900), bool watched = true}) async {
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    if (watched) {
      await tester.runAsync(() async {
        final Video video = FakeCatalog.make('v1', topic: 'music');
        await db.videos.recordWatchStart(video);
        await db.videos.updateProgress(video.id, const Duration(minutes: 5), video.duration);
      });
    }
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru', theme: ThemePreference.dark, zettiSound: false),
      size: size,
    );
    await app.go('/home');
    return (app, db);
  }

  Future<void> finish(WidgetTester tester, (AppHarness, AppDatabase) started) async {
    expect(tester.takeException(), isNull);
    await started.$1.stop();
    await tester.runAsync(started.$2.close);
  }

  testWidgets('the banner tells, continues and starts videos', (WidgetTester tester) async {
    final (AppHarness, AppDatabase) started = await launch(tester);
    final AppHarness app = started.$1;
    expect(find.text(ru.heroTitle), findsOneWidget);
    expect(find.text(ru.heroInfo), findsNothing);
    await app.tap(find.byTooltip(ru.details));
    expect(find.text(ru.heroInfo), findsOneWidget);

    await app.tap(find.byTooltip(ru.nextSlide));
    expect(find.text(ru.heroTitle), findsNothing);
    expect(find.text(ru.continueFrom('5:00')), findsOneWidget);
    await app.shot('banner-continue');
    await app.tap(find.byTooltip(ru.previousSlide));
    expect(find.text(ru.heroTitle), findsOneWidget);
    await app.tap(find.byTooltip(ru.previousSlide));
    expect(find.text(ru.heroTitle), findsNothing, reason: 'the last slide comes before the first');

    await app.tap(find.byTooltip(ru.nextSlide));
    await app.tap(find.byTooltip(ru.nextSlide));
    await app.tap(find.byKey(const ValueKey<String>('opening-play')));
    expect(tester.widget<VideoScreen>(find.byType(VideoScreen)).videoId, 'v1');
    await finish(tester, started);
  });

  testWidgets('the theme is one press away, and is kept', (WidgetTester tester) async {
    final (AppHarness, AppDatabase) started = await launch(tester);
    await started.$1.tap(find.byTooltip(ru.themeLight));
    expect(Theme.of(tester.element(find.text(ru.heroTitle))).brightness, Brightness.light);
    await started.$1.shot('home-light');
    await started.$1.tap(find.byTooltip(ru.themeDark));
    expect(Theme.of(tester.element(find.text(ru.heroTitle))).brightness, Brightness.dark);
    await finish(tester, started);
  });

  testWidgets('every place in the menu opens and is marked', (WidgetTester tester) async {
    final (AppHarness, AppDatabase) started = await launch(tester);
    final AppHarness app = started.$1;
    Finder marked(String label) => find.descendant(
      of: find.byWidgetPredicate(
        (Widget w) => w is Semantics && (w.properties.selected ?? false) && (w.properties.button ?? false),
      ),
      matching: find.text(label),
    );

    for (final (String label, LibraryTab? tab) in <(String, LibraryTab?)>[
      (ru.search, null),
      (ru.subscriptions, LibraryTab.subscriptions),
      (ru.playlists, LibraryTab.playlists),
      (ru.history, LibraryTab.history),
      (ru.library, LibraryTab.downloaded),
      (ru.settings, null),
      (ru.home, null),
    ]) {
      await app.tap(find.text(label));
      await app.settle();
      expect(marked(label), findsOneWidget, reason: '$label is marked');
      if (tab != null) expect(app.container.read(libraryTabProvider), tab);
    }

    await app.tap(find.text(ru.about));
    await app.settle(12);
    expect(find.text(ru.licenses).hitTestable(), findsOneWidget, reason: 'the page moves to the end');
    await app.shot('menu-about');
    await finish(tester, started);
  });

  testWidgets('without a history the banner still works on a phone', (WidgetTester tester) async {
    final (AppHarness, AppDatabase) started = await launch(tester, size: const Size(360, 740), watched: false);
    expect(find.text(ru.heroTitle), findsOneWidget);
    await started.$1.tap(find.byTooltip(ru.nextSlide));
    expect(find.text(ru.heroTitle), findsNothing);
    await started.$1.shot('banner-phone');
    await finish(tester, started);
  });
}
