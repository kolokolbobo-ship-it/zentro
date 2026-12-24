import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/local/app_folder.dart';
import 'package:zentro/data/backup/backup_service.dart';

/// Only a check looks at the cookies; the app has no code for it.
Future<Object?> inYouTubePage(String script) async => jsonDecode(
  (await const MethodChannel('app.zentro/youtube').invokeMethod<String>('evaluate', <String, Object?>{
    'folder': Platform.isWindows ? '${(await appDataFolder()).path}\\youtube' : '',
    'script': script,
  }))!,
);

/// Looks for the values of the cookies scripts can see, and for the names of
/// the hidden ones, everywhere outside the browser view: in every file of the
/// app and in a backup. Returns how many values and files
/// were compared; the values themselves are never printed.
Future<({int values, int files})> expectNoCookiesOutside(AppDatabase db) async {
  final String cookies = await inYouTubePage('document.cookie') as String? ?? '';
  final List<String> needles = <String>[
    for (final String cookie in cookies.split('; '))
      if (cookie.substring(cookie.indexOf('=') + 1) case final String value when value.length >= 16) value,
    'SAPISID',
    'SAPISIDHASH',
    '__Secure-1PSID',
    '__Secure-3PSID',
    'LOGIN_INFO',
    'SIDCC',
  ];
  final Directory support = await appDataFolder();
  final Directory root = Platform.isAndroid ? support.parent : support;
  final RegExp browser = RegExp(r'[\\/](youtube|app_webview|app_textures|code_cache|lib|flutter_assets)([\\/]|$)');
  int files = 0;
  Future<void> look(Directory folder) async {
    await for (final FileSystemEntity e in folder.list(followLinks: false)) {
      if (browser.hasMatch(e.path.substring(root.path.length))) continue;
      if (e is Directory) {
        await look(e);
      } else if (e is File) {
        final String text;
        try {
          text = latin1.decode(await e.readAsBytes());
        } on FileSystemException {
          continue; // Locked by the system.
        }
        files++;
        expect(needles.any(text.contains), isFalse, reason: 'a cookie in ${e.path}');
      }
    }
  }

  await look(root);
  final String backup = await BackupService(db).exportJson();
  expect(needles.any(backup.contains), isFalse, reason: 'a cookie in a backup');
  expect(files, greaterThan(0));
  return (values: needles.length - 6, files: files);
}
