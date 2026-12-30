import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/youtube_account/browser_session.dart';
import 'package:zentro/data/youtube_account/youtube_session.dart';

/// The browser of this computer. ZENTRO_LIVE=1 asks the real youtube.com,
/// without an account.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('zentro_browser'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('only browsers that are there can be chosen', () {
    File('${folder.path}/firefox').createSync();
    File('${folder.path}/chromium').createSync();
    final BrowserSession session = BrowserSession(environment: <String, String>{'PATH': '/none:${folder.path}'});
    expect(session.installed().map((SystemBrowser b) => (b.name, b.gecko)), <(String, bool)>[
      ('Firefox', true), ('Chromium', false), //
    ]);
    expect(BrowserSession(environment: const <String, String>{}).installed(), isEmpty);
  });

  for (final (bool gecko, String file, String table, String host) in <(bool, String, String, String)>[
    (true, 'cookies.sqlite', 'moz_cookies', 'host'),
    (false, 'Default/Cookies', 'cookies', 'host_key'),
  ]) {
    test('a sign-in is seen by the names of cookies, gecko: $gecko', () async {
      final SystemBrowser browser = SystemBrowser('x', 'X', '/x', gecko: gecko);
      expect(await BrowserSession.signedIn(browser, folder.path), isFalse);
      Directory('${folder.path}/Default').createSync();
      final Database db = await databaseFactoryFfi.openDatabase('${folder.path}/$file');
      await db.execute('PRAGMA journal_mode=WAL');
      await db.execute('CREATE TABLE $table (name TEXT, $host TEXT)');
      await db.insert(table, <String, Object?>{'name': 'SAPISID', host: '.google.com'});
      expect(await BrowserSession.signedIn(browser, folder.path), isFalse, reason: 'Google alone is not YouTube yet');
      await db.insert(table, <String, Object?>{'name': 'SAPISID', host: '.youtube.com'});
      expect(await BrowserSession.signedIn(browser, folder.path), isTrue, reason: 'while the browser has it open');
      await db.close();
      expect(folder.listSync().where((FileSystemEntity e) => e.path.contains('look')), isEmpty);
    });
  }

  final bool live = Platform.environment['ZENTRO_LIVE'] == '1';
  for (final SystemBrowser b in live ? BrowserSession().installed() : const <SystemBrowser>[]) {
    test('${b.name} loads youtube.com without a window', () async {
      final Directory data = Directory('${folder.path}/youtube')..createSync();
      File('${data.path}/browser').writeAsStringSync(b.id);
      final BrowserSession browser = BrowserSession(folder: () async => data);
      addTearDown(() => browser.call('rest', const <String, Object?>{}));
      final YouTubeSession session = YouTubeSession(const MethodChannel('none'), browser);
      expect(await session.check(), isFalse, reason: 'nobody is signed in');
      final Map<String, dynamic> page = await session.browse(id: 'FEwhat_to_watch', language: 'en');
      expect(page, contains('responseContext'));
      await session.signOut();
      expect(data.existsSync(), isFalse);
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
