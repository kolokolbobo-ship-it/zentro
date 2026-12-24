import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/youtube_transfer_controller.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/design/zetti3d/zetti_animation.dart';
import 'package:zentro/features/home/home_screen.dart';
import 'package:zentro/features/profile/person_avatar.dart';
import 'package:zentro/features/profile/welcome_screen.dart';
import 'package:zentro/features/transfer/youtube_transfer_screen.dart';
import 'package:zentro/playback/zetti_sounds.dart';

import 'support/app_harness.dart';
import 'support/fake_youtube.dart';

/// The welcome and the profile, pressed like a person would.
void main() {
  setUpAll(AppHarness.loadFonts);

  Finder key(String name) => find.byKey(ValueKey<String>(name));
  final List<ZettiAnimation> cues = <ZettiAnimation>[];
  setUp(cues.clear);

  Future<AppHarness> launch(
    WidgetTester tester,
    AppDatabase database, {
    Size size = const Size(1280, 800),
    bool youTube = false,
  }) async {
    final ProfileState initial = (await tester.runAsync(() => ProfileController.load(database.db)))!;
    return AppHarness.start(
      tester,
      database: database,
      settings: const AppSettings(languageCode: 'ru', zettiSound: false),
      size: size,
      overrides: <Override>[
        initialProfileProvider.overrideWithValue(initial),
        youTubeSessionProvider.overrideWithValue(FakeYouTube(available: youTube)),
        zettiCueProvider.overrideWithValue((ZettiAnimation a, ZettiLine? _) => cues.add(a)),
      ],
    );
  }

  Future<void> finish(WidgetTester tester, AppHarness app, AppDatabase database) async {
    expect(tester.takeException(), isNull);
    await app.stop();
    await tester.runAsync(database.close);
  }

  final AppStrings ru = stringsForLocale('ru');

  for (final (String name, Size size) in <(String, Size)>[
    ('window', const Size(1280, 800)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets('$name: a nickname and a picture, home, and no welcome again', (WidgetTester tester) async {
      final AppDatabase database = (await tester.runAsync(AppHarness.openDatabase))!;
      AppHarness app = await launch(tester, database, size: size);
      await app.waitFor(key('welcome-start'));
      expect(find.byType(HomeScreen), findsNothing);
      // Nothing about email, passwords or signing in.
      expect(find.textContaining(RegExp('почт|парол|Войти', caseSensitive: false)), findsNothing);
      await tester.enterText(key('profile-name'), '  Ким ');
      await app.tap(key('avatar-preset:2'));
      await app.shot('profile-$name-welcome');
      await app.tap(key('welcome-start'));
      await app.waitFor(find.byType(HomeScreen));
      expect(cues, <ZettiAnimation>[ZettiAnimation.welcome, ZettiAnimation.welcomeChoice]);
      await app.stop();

      app = await launch(tester, database, size: size);
      expect(find.byType(HomeScreen), findsOneWidget);
      await app.go('/settings');
      expect(find.text('Ким'), findsOneWidget);
      expect(tester.widget<PersonAvatar>(find.byType(PersonAvatar)).avatar, 'preset:2');
      await app.shot('profile-$name-settings');
      await app.tap(key('edit-profile'));
      await app.waitFor(key('profile-save'));
      await app.shot('profile-$name-editor');
      await tester.enterText(key('profile-name'), '');
      await app.tap(key('profile-save'));
      expect(find.text(ru.profileNoName), findsOneWidget);
      expect(app.untranslated, isEmpty);
      await finish(tester, app, database);
    });
  }

  testWidgets('the nickname may stay empty, and YouTube is offered once', (WidgetTester tester) async {
    final AppDatabase database = (await tester.runAsync(AppHarness.openDatabase))!;
    AppHarness app = await launch(tester, database, youTube: true);
    await app.tap(key('welcome-start'));
    await app.waitFor(find.byType(YouTubeTransferScreen));
    expect(app.container.read(youTubeTransferProvider).connected, isFalse);
    await app.tap(key('transfer-skip'));
    await app.waitFor(find.byType(HomeScreen));
    await app.stop();
    app = await launch(tester, database, youTube: true);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(YouTubeTransferScreen), findsNothing);
    await finish(tester, app, database);
  });

  testWidgets('the voice-over is chosen in Settings and reaches the player', (WidgetTester tester) async {
    final AppDatabase database = (await tester.runAsync(AppHarness.openDatabase))!;
    final AppHarness app = await launch(tester, database);
    await app.container.read(profileProvider.notifier).leaveWelcome();
    await app.settle();
    await app.go('/settings');
    await tester.scrollUntilVisible(key('audio-language'), 200, scrollable: find.byType(Scrollable).hitTestable().first);
    await app.settle();
    await app.shot('settings-voice-over');
    await app.tap(key('audio-language'));
    await app.tap(find.text(ru.audioAsInterface).last);
    expect(app.container.read(settingsControllerProvider).audioLanguage, 'interface');
    expect(app.container.read(playbackControllerProvider).audioLanguage, 'ru');
    final AppSettings saved = (await tester.runAsync(app.container.read(settingsRepositoryProvider).load))!;
    expect(saved.spokenLanguage, 'ru');
    await finish(tester, app, database);
  });

  testWidgets('a photo of any size becomes a small square', (WidgetTester tester) async {
    await tester.runAsync(() async {
      final img.Image big = img.Image(width: 2400, height: 900);
      for (final img.Pixel p in big) {
        p.setRgb(p.x % 256, p.y % 256, (p.x * p.y) % 256);
      }
      final Uint8List small = await preparePhoto(img.encodePng(big));
      expect(small.length, lessThanOrEqualTo(16 * 1024));
      final img.Image result = img.decodeJpg(small)!;
      expect(<int>[result.width, result.height], <int>[160, 160]);
      await expectLater(preparePhoto(Uint8List.fromList(<int>[1, 2, 3])), throwsA(anything));
    });
  });
}
