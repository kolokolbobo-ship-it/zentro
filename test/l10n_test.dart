import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/constants.dart';
import 'package:zentro/core/l10n/app_strings.dart';

void main() {
  test('stringsForLocale picks Russian and falls back to English', () {
    expect(stringsForLocale('ru').home, 'Главная');
    expect(stringsForLocale('ru_RU').home, 'Главная');
    expect(stringsForLocale('en').home, 'Home');
    expect(stringsForLocale('de').home, 'Start');
    expect(stringsForLocale('uk').home, 'Головна');
    expect(stringsForLocale('xx').home, 'Home');
  });

  final Map<String, String> english = stringsForLocale('en').values;
  final RegExp placeholder = RegExp(r'\{\w+\}');
  // Number of plural forms each language needs.
  const Map<String, int> forms = <String, int>{'ru': 3, 'uk': 3, 'pl': 3, 'ja': 1, 'ko': 1};

  test('every language offered in Settings is complete', () {
    for (final String code in supportedLanguages.keys) {
      final AppStrings strings = stringsForLocale(code);
      expect(strings.languageCode, code);
      expect(strings.values.keys.toSet(), english.keys.toSet(), reason: code);
      english.forEach((String key, String source) {
        final String text = strings.values[key]!;
        final String where = '$code.$key';
        expect(text.trim(), isNotEmpty, reason: where);
        final List<String> parts = text.split('|');
        final bool plural = source.contains('{n}');
        expect(
          parts.length,
          // Where the word does not change, one form is enough.
          plural ? anyOf(1, forms[code] ?? 2) : source.split('|').length,
          reason: where,
        );
        Set<String> names(String s) =>
            placeholder.allMatches(s).map((Match m) => m[0]!).toSet();
        // In a plural each form stands alone, so each needs the number.
        for (final String part in plural ? parts : <String>[text]) {
          expect(names(part), names(source), reason: where);
        }
      });
    }
  });

  test('plural forms follow the rules of the language', () {
    final AppStrings ru = stringsForLocale('ru');
    expect(
      <String>[for (final int n in <int>[1, 2, 5, 11, 21, 22, 111]) ru.daysAgo(n)],
      <String>[
        '1 день назад', '2 дня назад', '5 дней назад', '11 дней назад',
        '21 день назад', '22 дня назад', '111 дней назад',
      ],
    );
    expect(stringsForLocale('en').daysAgo(1), '1 day ago');
    expect(stringsForLocale('en').daysAgo(2), '2 days ago');
  });

  test('region names match the list of regions', () {
    for (final String code in supportedLanguages.keys) {
      expect(stringsForLocale(code).regionNames, hasLength(supportedRegions.length), reason: code);
    }
  });

  testWidgets('context.strings resolves through the delegate', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: const <Locale>[Locale('en'), Locale('ru')],
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppStringsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (BuildContext context) => Text(context.strings.home),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Главная'), findsOneWidget);
  });
}
