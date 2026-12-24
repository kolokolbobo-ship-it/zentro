import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/core/failures.dart';
import 'package:zentro/data/backup/backup_service.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/repositories/settings_repository.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;

  setUp(() async {
    database = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('schema seeds the system Watch later playlist', () async {
    final List<Map<String, Object?>> rows = await database.db.query(
      'playlists',
      where: 'id = ?',
      whereArgs: <Object?>['system_watch_later'],
    );
    expect(rows, hasLength(1));
    expect(rows.first['is_system'], 1);
  });

  test('cache honours TTL and purges expired rows', () async {
    final DateTime now = DateTime.utc(2026, 12, 14, 10);
    await database.cache.write(
      'catalog:US',
      jsonEncode(<String, Object?>{'items': <String>['a']}),
      ttl: const Duration(hours: 6),
      now: now,
    );

    expect(await database.cache.read('catalog:US', now: now.add(const Duration(hours: 5))), isNotNull);
    expect(await database.cache.read('catalog:US', now: now.add(const Duration(hours: 7))), isNull);
    expect(await database.cache.entryCount(), 0);

    await database.cache.write('one', '1', ttl: const Duration(minutes: 1), now: now);
    await database.cache.write('two', '2', ttl: const Duration(hours: 1), now: now);
    expect(await database.cache.purgeExpired(now: now.add(const Duration(minutes: 30))), 1);
    expect(await database.cache.entryCount(), 1);
  });

  test('favorites and history survive a backup round trip', () async {
    const Video video = Video(
      id: 'video-1',
      title: 'Saved video',
      channelId: 'channel-1',
      channelTitle: 'Channel One',
      duration: Duration(minutes: 3),
      viewCount: 42,
    );

    await database.videos.upsert(video);
    await database.library.toggleFavorite(video);
    await database.videos.recordWatchStart(video, position: const Duration(seconds: 30));
    await database.settings.set('ui.theme', 'dark');
    await database.settings.set('youtube.transfer', '{"connected":true}');

    final String backup = await BackupService(database).exportJson();
    final Map<String, dynamic> json = jsonDecode(backup) as Map<String, dynamic>;
    expect(json['app'], 'zentro');
    expect(json['settings'], containsPair('ui.theme', 'dark'));
    expect(json['settings'], isNot(contains('youtube.transfer')), reason: 'the sign-in stays on its device');
    expect(backup, isNot(contains('api')));

    await database.db.delete('playlist_items');
    await database.db.delete('history');
    await database.db.delete('favorites');
    await database.db.delete('videos');
    await database.db.delete('settings');
    await database.settings.set('youtube.transfer', 'of this device');

    await BackupService(database).importJson(backup);

    expect(await database.library.isFavorite('video-1'), isTrue);
    expect(await database.videos.historyCount(), 1);
    final Video? restored = await database.videos.get('video-1');
    expect(restored?.title, 'Saved video');
    expect(restored?.duration, const Duration(minutes: 3));
    expect(await database.settings.get('ui.theme'), 'dark');
    expect(await database.settings.get('youtube.transfer'), 'of this device');
  });

  test('typed settings round trip and default when unset', () async {
    final SettingsRepository repository = SettingsRepository(database.settings);

    final AppSettings defaults = await repository.load();
    expect(defaults.theme, ThemePreference.dark);
    expect(defaults.regionCode, 'US');
    expect(defaults.languageCode, 'en');
    expect(defaults.recordHistory, isTrue);

    await repository.save(
      defaults.copyWith(
        theme: ThemePreference.light,
        regionCode: 'DE',
        languageCode: 'de',
        recordHistory: false,
        autoplay: false,
      ),
    );

    final AppSettings loaded = await repository.load();
    expect(loaded.theme, ThemePreference.light);
    expect(loaded.regionCode, 'DE');
    expect(loaded.languageCode, 'de');
    expect(loaded.recordHistory, isFalse);
    expect(loaded.autoplay, isFalse);
    expect(loaded.resumePlayback, isTrue);
  });

  test('backup import rejects foreign or newer files', () async {
    final BackupService service = BackupService(database);
    await expectLater(
      service.importJson('{"app":"other","format":1}'),
      throwsA(isA<AppFailure>()),
    );
    await expectLater(
      service.importJson('{"app":"zentro","format":99}'),
      throwsA(isA<AppFailure>()),
    );
    await expectLater(service.importJson('not json'), throwsA(isA<AppFailure>()));
  });

  test('a library from before accounts is kept when the app is updated', () async {
    final Directory folder = Directory.systemTemp.createTempSync('zentro_upgrade_test');
    final String path = '${folder.path}/zentro.db';
    Future<AppDatabase> open() => AppDatabase.open(path: path, factory: databaseFactoryFfi);
    Future<List<Map<String, Object?>>> schema(AppDatabase d) => d.db.rawQuery(
      "SELECT name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
    );

    // Version 4 only added this table to version 3.
    AppDatabase old = await open();
    await old.library.createPlaylist(name: 'Mine');
    await old.db.execute('DROP TABLE account_state');
    await old.db.execute('PRAGMA user_version = 3');
    await old.close();

    old = await open();
    expect(await schema(old), await schema(database));
    expect((await old.library.playlists()).map((LocalPlaylist p) => p.name), contains('Mine'));
    await old.close();
    folder.deleteSync(recursive: true);
  });
}
