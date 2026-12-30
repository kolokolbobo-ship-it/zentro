import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/app/youtube_transfer_controller.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube_account/browser_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'support/app_harness.dart';
import 'support/fake_youtube.dart';

void main() {
  setUpAll(AppHarness.loadFonts);
  final AppStrings ru = stringsForLocale('ru');
  const SystemBrowser firefox = SystemBrowser('firefox', 'Firefox', '/f', gecko: true);
  const SystemBrowser wolf = SystemBrowser('librewolf', 'LibreWolf', '/l', gecko: true);
  const ValueKey<String> connect = ValueKey<String>('transfer-connect');

  Future<FakeYouTube> open(WidgetTester tester, List<SystemBrowser> browsers, Future<void> Function(AppHarness) act) async {
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final FakeYouTube youtube = FakeYouTube()..browsers = browsers;
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru', theme: ThemePreference.dark, zettiSound: false),
      overrides: <Override>[youTubeSessionProvider.overrideWithValue(youtube)],
    );
    await app.go('/youtube-transfer');
    await app.tap(find.byKey(connect));
    await act(app);
    expect(tester.takeException(), isNull);
    await app.stop();
    await tester.runAsync(db.close);
    return youtube;
  }

  testWidgets('the person chooses the browser to sign in with', (WidgetTester tester) async {
    final FakeYouTube youtube = await open(tester, const <SystemBrowser>[firefox, wolf], (AppHarness app) async {
      expect(find.text(ru.browserChoice), findsOneWidget);
      await app.shot('browser-choice');
      await app.tap(find.text('LibreWolf'));
    });
    expect(youtube.chosen, wolf);
    expect(youtube.signedIn, isTrue);
  });

  testWidgets('closing the question signs nobody in', (WidgetTester tester) async {
    final FakeYouTube youtube = await open(tester, const <SystemBrowser>[firefox, wolf], (AppHarness app) async {
      await tester.tapAt(const Offset(5, 5));
      await app.settle();
    });
    expect(youtube.signedIn, isFalse);
  });

  testWidgets('one browser, or none to choose, asks nothing', (WidgetTester tester) async {
    for (final List<SystemBrowser> list in const <List<SystemBrowser>>[<SystemBrowser>[firefox], <SystemBrowser>[]]) {
      final FakeYouTube youtube = await open(tester, list, (AppHarness app) async {
        expect(find.text(ru.browserChoice), findsNothing);
      });
      expect(youtube.signedIn, isTrue);
      expect(youtube.chosen, list.firstOrNull);
    }
  });
}
