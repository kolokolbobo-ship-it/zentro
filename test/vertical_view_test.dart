import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/features/common/labels.dart';
import 'package:zentro/features/vertical/vertical_screen.dart';
import 'package:zentro/playback/player_view.dart';

import 'support/app_harness.dart';
import 'support/fake_vertical.dart';
import 'support/scripted_player.dart';

void main() {
  setUpAll(AppHarness.loadFonts);
  setUp(() => PlayerView.testPicture = const ColoredBox(color: Color(0xFF30204A), child: SizedBox.expand()));
  tearDown(() => PlayerView.testPicture = null);
  final AppStrings ru = stringsForLocale('ru');

  late FakeVertical source;
  late AppDatabase db;

  Future<AppHarness> launch(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    AppSettings settings = const AppSettings(languageCode: 'ru', zettiSound: false),
  }) async {
    source = FakeVertical();
    db = (await tester.runAsync(AppHarness.openDatabase))!;
    return AppHarness.start(tester, database: db, settings: settings, size: size, overrides: source.overrides);
  }

  Future<void> close(WidgetTester tester, AppHarness app) async {
    expect(tester.takeException(), isNull);
    await app.stop();
    await tester.runAsync(db.close);
  }

  String? playing() => source.players.where((ScriptedPlayer p) => p.snapshot.isPlaying).singleOrNull?.videoId;

  testWidgets('opens from home and the menu, and goes when it is off', (WidgetTester tester) async {
    for (final Size size in const <Size>[Size(400, 860), Size(1280, 800)]) {
      final AppHarness app = await launch(tester, size: size);
      await app.go('/home');
      await app.tap(find.text('Vertical'));
      await app.settle();
      expect(find.byType(VerticalScreen), findsOneWidget);
      expect(playing(), isNotNull);
      await app.shot('vertical-${size.width.round()}');
      await app.tap(find.byTooltip(ru.back).last);
      await app.settle();
      expect(find.byType(VerticalScreen), findsNothing);
      expect(source.players.every((ScriptedPlayer p) => p.disposed), isTrue);
      await close(tester, app);

      final AppHarness off = await launch(
        tester,
        size: size,
        settings: const AppSettings(languageCode: 'ru', zettiSound: false, vertical: false),
      );
      await off.go('/home');
      expect(find.text('Vertical'), findsNothing);
      expect(source.asked, isEmpty);
      await close(tester, off);
    }
  });

  testWidgets('wheel, keys and swipe turn one video at a time', (WidgetTester tester) async {
    final AppHarness app = await launch(tester);
    await app.go('/vertical');
    await app.settle();
    final List<String?> seen = <String?>[playing()];
    final Offset middle = tester.getCenter(find.byType(PageView));

    // The guard against double turns looks at the real clock.
    Future<void> after(Future<void> Function() action) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await action();
      await app.settle(10);
      seen.add(playing());
    }

    await after(() => tester.sendEventToBinding(PointerScrollEvent(position: middle, scrollDelta: const Offset(0, 120))));
    await after(() => tester.sendKeyEvent(LogicalKeyboardKey.arrowDown));
    await after(() => tester.fling(find.byType(PageView), const Offset(0, -400), 1500));
    expect(seen.whereType<String>().toSet(), hasLength(4), reason: '$seen');
    await after(() => tester.sendKeyEvent(LogicalKeyboardKey.arrowUp));
    expect(seen.last, seen[2]);
    expect(source.players, hasLength(2));

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await app.settle();
    expect(playing(), isNull);
    await close(tester, app);
  });

  testWidgets('likes, saves and shows comments only where there are some', (WidgetTester tester) async {
    final AppHarness app = await launch(tester, size: const Size(400, 860));
    await app.go('/vertical');
    await tester.pump(const Duration(milliseconds: 700));
    await app.settle();
    // Not `app.tap`: it would scroll the feed to bring the button into view.
    await tester.tap(find.byTooltip(ru.like).first);
    await app.settle();
    expect(await tester.runAsync(() => db.library.isLiked(playing()!)), isTrue);
    expect(find.byTooltip(ru.saveToPlaylist), findsWidgets);
    expect(find.byTooltip(ru.share), findsWidgets);
    await tester.tap(find.byTooltip(ru.comments));
    await app.settle();
    expect(find.text('Comment first 0'), findsOneWidget);
    await app.shot('vertical-comments');
    await app.tap(find.text(ru.loadMore));
    await app.settle();
    expect(find.text('Comment second 0'), findsOneWidget);
    await close(tester, app);
  });

  testWidgets('without comments there is no button for them', (WidgetTester tester) async {
    final AppHarness app = await launch(tester);
    source.hasComments = false;
    await app.go('/vertical');
    await tester.pump(const Duration(milliseconds: 700));
    await app.settle();
    expect(find.byTooltip(ru.like), findsWidgets);
    expect(find.byTooltip(ru.comments), findsNothing);
    await close(tester, app);
  });

  testWidgets('a wide video is passed over', (WidgetTester tester) async {
    final AppHarness again = await launch(tester);
    // The first video of every topic.
    source.shapes.wide.addAll(<String>[for (final String id in topicIds) '${topicTitle(ru, id)}-0-0']);
    await again.go('/vertical');
    await again.settle(10);
    expect(source.shapes.wide, isNot(contains(playing())));
    expect(playing(), endsWith('-0-1'));
    await close(tester, again);
  });

  testWidgets('suggests a break once, only when asked to', (WidgetTester tester) async {
    final AppHarness app = await launch(
      tester,
      settings: const AppSettings(languageCode: 'ru', zettiSound: false, verticalReminderMinutes: 10),
    );
    await app.go('/vertical');
    await app.settle();
    await tester.pump(const Duration(minutes: 10));
    await app.settle();
    expect(find.text(ru.breakTitle), findsOneWidget);
    expect(playing(), isNull);
    await app.tap(find.text(ru.breakStay));
    await app.settle();
    expect(playing(), isNotNull);
    await tester.pump(const Duration(minutes: 30));
    await app.settle();
    expect(find.text(ru.breakTitle), findsNothing);
    await close(tester, app);
  });
}
