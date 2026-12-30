import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/local/daos/download_dao.dart';
import 'package:zentro/data/youtube/models.dart';

/// `fixtures/zentro_1_5_0.db` was written by the code of Zentro 1.5.0 itself.
void main() {
  test('an update from 1.5.0 keeps the whole library', () async {
    sqfliteFfiInit();
    final Directory folder = Directory.systemTemp.createTempSync('zentro_update');
    addTearDown(() => folder.deleteSync(recursive: true));
    final String path = '${folder.path}/zentro.db';
    File('test/fixtures/zentro_1_5_0.db').copySync(path);

    final Database old = await databaseFactoryFfi.openDatabase(path);
    expect(await old.getVersion(), 6);
    final List<String> tables = <String>[
      for (final Map<String, Object?> row in await old.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name <> 'android_metadata'",
      ))
        row['name']! as String,
    ];
    final Map<String, List<Map<String, Object?>>> before = <String, List<Map<String, Object?>>>{
      for (final String table in tables) table: await old.query(table),
    };
    await old.close();

    final AppDatabase updated = await AppDatabase.open(path: path, factory: databaseFactoryFfi);
    expect(await updated.db.getVersion(), AppDatabase.schemaVersion);
    for (final String table in tables) {
      final List<Map<String, Object?>> after = await updated.db.query(table);
      expect(after, hasLength(before[table]!.length), reason: table);
      for (final (int i, Map<String, Object?> row) in before[table]!.indexed) {
        row.forEach((String column, Object? value) => expect(after[i][column], value, reason: '$table.$column'));
      }
    }
    final LocalPlaylist mine = (await updated.library.playlists()).firstWhere((LocalPlaylist p) => !p.isSystem);
    expect((mine.name, mine.itemCount), ('Mine', 3));
    final List<DownloadRecord> downloads = await updated.downloads.completedForVideo('video-1');
    expect(downloads.single.videoPath, '/downloads/video.mp4');

    final AppDatabase fresh = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    Future<List<Map<String, Object?>>> schema(AppDatabase d) => d.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' AND name <> 'android_metadata' ORDER BY name",
    );
    expect(await schema(updated), await schema(fresh));
    await updated.close();
    await fresh.close();
  });
}
