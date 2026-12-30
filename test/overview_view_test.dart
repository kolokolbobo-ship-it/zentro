import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/features/overview/overview_screen.dart';

import 'support/app_harness.dart';

void main() {
  setUpAll(AppHarness.loadFonts);
  final AppStrings ru = stringsForLocale('ru');

  Future<(AppHarness, AppDatabase)> launch(WidgetTester tester, Size size) async {
    final AppDatabase db = (await tester.runAsync(AppHarness.openDatabase))!;
    final AppHarness app = await AppHarness.start(
      tester,
      database: db,
      settings: const AppSettings(languageCode: 'ru', theme: ThemePreference.dark, zettiSound: false),
      size: size,
    );
    return (app, db);
  }

  testWidgets('a phone gets there from home, a computer from the menu', (WidgetTester tester) async {
    for (final Size size in const <Size>[Size(400, 860), Size(1280, 800)]) {
      final (AppHarness app, AppDatabase db) = await launch(tester, size);
      await app.go('/home');
      await app.tap(find.text(ru.overview));
      expect(find.byType(OverviewScreen), findsOneWidget);
      expect(find.text(ru.overviewHint), findsOneWidget);
      expect(find.text(ru.moreLikeThis), findsWidgets);
      await app.shot('overview-${size.width.round()}');
      expect(tester.takeException(), isNull);
      await app.stop();
      await tester.runAsync(db.close);
    }
  });

  testWidgets('answers act at once, with a way back', (WidgetTester tester) async {
    final (AppHarness app, AppDatabase db) = await launch(tester, const Size(1280, 800));
    await app.go('/overview');
    final Finder cards = find.byWidgetPredicate(
      (Widget w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('overview-'),
    );
    final Key first = tester.widget(cards.first).key!;
    await app.tap(find.descendant(of: find.byKey(first), matching: find.text(ru.notInterested)));
    await app.settle();
    expect(find.byKey(first), findsNothing);
    await app.tap(find.text(ru.undo));
    await app.settle();
    expect(find.byKey(first), findsOneWidget);

    await app.tap(find.descendant(of: find.byKey(first), matching: find.text(ru.moreLikeThis)));
    await app.settle();
    expect(find.byKey(first), findsOneWidget, reason: 'it stays under the finger');
    expect(find.textContaining('Вы просили больше'), findsWidgets);
    expect(tester.takeException(), isNull);
    await app.stop();
    await tester.runAsync(db.close);
  });
}
