import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/l10n/app_strings.dart';

void main() {
  test('stringsForLocale picks Russian and falls back to English', () {
    expect(stringsForLocale('ru').home, 'Главная');
    expect(stringsForLocale('ru_RU').home, 'Главная');
    expect(stringsForLocale('en').home, 'Home');
    expect(stringsForLocale('de').home, 'Home');
    expect(stringsForLocale('uk').home, 'Home');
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
