import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/profile/local_profiles.dart';

/// Older versions kept a library for every account. All of them become the one
/// library of this device: nothing may be lost, overwritten or doubled.
const String shelf =
    'CREATE TABLE stashed_rows (id INTEGER PRIMARY KEY, owner TEXT NOT NULL, name TEXT NOT NULL, data TEXT NOT NULL)';

void main() {
  sqfliteFfiInit();
  late AppDatabase database;
  late LocalProfiles profiles;

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
    profiles = LocalProfiles(database.db);
    // What version 1.3 had, and an update leaves until the libraries are moved.
    await database.db.execute(shelf);
  });
  tearDown(() => database.close());

  Future<void> run(String sql) => database.db.execute(sql);
  Future<void> note(String key, String value) =>
      database.db.insert('account_state', <String, Object?>{'key': key, 'value': value});

  Future<void> fill(String who, {int at = 1000}) async {
    for (final String v in <String>['shared', '$who-video']) {
      await run("INSERT OR IGNORE INTO videos (id, title, updated_at) VALUES ('$v', '$v', 1)");
      await run("INSERT INTO history VALUES ('$v', ${at * 2}, 9000, 2, $at)");
      await run("INSERT INTO likes VALUES ('$v', $at)");
      await run("INSERT INTO playlist_items VALUES ('system_watch_later', '$v', ${v == 'shared' ? 0 : 1}, $at)");
    }
    await run("INSERT OR IGNORE INTO channels (id, title, updated_at) VALUES ('$who-channel', 'C', 1)");
    await run("INSERT INTO subscriptions VALUES ('$who-channel', $at)");
    await run("INSERT INTO playlists VALUES ('$who-list', 'Music', 'about', 0, $at, $at)");
    await run("INSERT INTO playlist_items VALUES ('$who-list', '$who-video', 0, $at)");
    await run("INSERT INTO playlist_items VALUES ('$who-list', 'shared', 1, $at)");
    await run("INSERT INTO search_history VALUES ('$who search', 3, $at)");
    await run("INSERT INTO blocked_categories VALUES ('$who-topic', 'T', $at)");
    await run("INSERT INTO dismissed_videos VALUES ('$who-x', $at)");
    await run("INSERT INTO interest_seeds VALUES ('takeout', 'topic', '$who', '', 1.5, 2, $at)");
    await run("INSERT OR REPLACE INTO settings VALUES ('recommendations.reset_at', '$at')");
  }

  const List<String> tables = <String>[
    'history', 'likes', 'favorites', 'subscriptions', 'playlists', 'playlist_items', 'search_history',
    'interest_seeds', 'blocked_categories', 'dismissed_videos', 'settings', //
  ];

  /// Everything a person would miss, in a comparable form.
  Future<Map<String, Object?>> library() async => <String, Object?>{
    for (final String table in tables)
      table: (await database.db.query(
        table,
        columns: table == 'playlists' ? <String>['id', 'name', 'description', 'created_at'] : null,
        where: table == 'playlists' ? 'is_system = 0' : null,
      )).map(jsonEncode).toList()..sort(),
  };

  /// Puts the library in use on the shelf, in the way version 1.3 did.
  Future<void> stash(String owner) async {
    for (final String table in tables) {
      for (final Map<String, Object?> row in await database.db.query(table)) {
        if (table == 'playlists' && row['is_system'] == 1) continue;
        final bool later = table == 'playlist_items' && row['playlist_id'] == 'system_watch_later';
        await database.db.insert('stashed_rows', <String, Object?>{
          'owner': owner,
          'name': later ? 'watch_later' : table,
          'data': jsonEncode(row),
        });
      }
    }
    // Only now: deleting a playlist takes its videos along.
    for (final String table in tables) {
      await database.db.delete(table, where: table == 'playlists' ? 'is_system = 0' : null);
    }
  }

  Future<int> count(String table) async =>
      (await database.db.rawQuery('SELECT COUNT(*) FROM $table')).single.values.single! as int;

  test('a library in use by an account stays, and the account is forgotten', () async {
    await fill('anna');
    final Map<String, Object?> before = await library();
    await note('owner', 'ZN-A');
    await note('owner_kind', 'device');
    await note('photo', 'ZN-A/photo:1|AAAA');
    await note('welcome', 'done');
    await profiles.retireAccounts();
    expect(await library(), before);
    // Whoever had an account is asked for a nickname, once.
    expect(await count('account_state'), 0);
    expect(await profiles.welcomed(), isFalse);
    await profiles.setWelcomed();
    await profiles.retireAccounts();
    expect(await profiles.welcomed(), isTrue);
  });

  test('a library that waited alone comes back exactly', () async {
    await fill('guest');
    final Map<String, Object?> guest = await library();
    await stash('local');
    expect(await count('history'), 0);
    await note('owner', 'ZN-A');
    await profiles.retireAccounts();
    expect(await library(), guest);
    expect(await count("sqlite_master WHERE name = 'stashed_rows'"), 0);
  });

  test('all waiting libraries join the one in use, and nothing doubles', () async {
    await fill('anna', at: 5000);
    await stash('ZN-A');
    await fill('boris', at: 3000);
    await stash('ZN-B');
    await fill('guest');
    await profiles.retireAccounts();
    expect(<int>[await count('history'), await count('likes'), await count('subscriptions')], <int>[4, 4, 3]);
    expect(await count("playlist_items WHERE playlist_id = 'system_watch_later'"), 4);
    // Everybody had a playlist called "Music".
    expect(await count('playlists WHERE is_system = 0'), 1);
    expect(await count("playlist_items WHERE playlist_id <> 'system_watch_later'"), 4);
    // Of the video watched everywhere the latest position stays.
    final Map<String, Object?> shared = (await database.db.query('history', where: "video_id = 'shared'")).single;
    expect(<Object?>[shared['watched_at'], shared['position_ms']], <int>[5000, 10000]);
    // A setting in use is not overwritten.
    expect((await database.db.query('settings', where: "key = 'recommendations.reset_at'")).single['value'], '1000');
    expect(await count("sqlite_master WHERE name = 'stashed_rows'"), 0);
    final Map<String, Object?> once = await library();
    await profiles.retireAccounts();
    expect(await library(), once);
  });

  test('an update from version 1.3 keeps every library', () async {
    final Directory folder = Directory.systemTemp.createTempSync('zentro_v5');
    addTearDown(() => folder.deleteSync(recursive: true));
    Future<AppDatabase> open() =>
        AppDatabase.open(path: '${folder.path}/zentro.db', factory: databaseFactoryFfiNoIsolate);
    Future<Set<Object?>> names(AppDatabase d) async => <Object?>{
      for (final Map<String, Object?> r in await d.db.query('sqlite_master')) r['name'],
    };
    AppDatabase old = await open();
    final Set<Object?> fresh = await names(old);
    for (final String sql in <String>[
      shelf,
      'CREATE INDEX idx_stashed_owner ON stashed_rows(owner, name)',
      'CREATE TABLE sync_state (collection TEXT NOT NULL, key TEXT NOT NULL, dirty INTEGER NOT NULL DEFAULT 0)',
      'CREATE INDEX idx_sync_dirty ON sync_state(dirty)',
      'CREATE TABLE youtube_items (kind TEXT NOT NULL, item_id TEXT NOT NULL)',
      "INSERT INTO videos (id, title, updated_at) VALUES ('used', '', 1), ('waiting', '', 1)",
      "INSERT INTO likes VALUES ('used', 1)",
      '''INSERT INTO stashed_rows (owner, name, data) VALUES ('ZN-A', 'likes', '{"video_id":"waiting","liked_at":2}')''',
      'PRAGMA user_version = 5',
    ]) {
      await old.db.execute(sql);
    }
    await old.close();

    old = await open();
    addTearDown(() => old.close());
    expect(await old.db.query('stashed_rows'), hasLength(1), reason: 'not moved yet, so not thrown away');
    await ProfileController.load(old.db);
    expect(await old.library.likedVideoIds(), <String>{'used', 'waiting'});
    expect(await names(old), fresh);
  });

  test('two playlists of one name on one side stay two', () async {
    await fill('guest');
    await run("INSERT INTO playlists VALUES ('second', 'Music', '', 0, 1, 1)");
    final Map<String, Object?> before = await library();
    await stash('local');
    await profiles.retireAccounts();
    expect(await library(), before);
  });

  test('a move that fails half-way changes nothing and works the next time', () async {
    await fill('anna', at: 5000);
    await stash('ZN-A');
    await fill('guest');
    await note('owner', 'ZN-B');
    final Map<String, Object?> before = await library();
    final int waiting = await count('stashed_rows');
    // In the middle of the move.
    await run("CREATE TRIGGER broken BEFORE INSERT ON search_history BEGIN SELECT RAISE(ABORT, 'disk full'); END");
    // The app opens all the same.
    expect((await ProfileController.load(database.db)).welcome, isTrue);
    expect(await library(), before);
    expect(await count('stashed_rows'), waiting);
    expect(await count("account_state WHERE key = 'owner'"), 1);
    await run('DROP TRIGGER broken');
    await profiles.retireAccounts();
    expect(await count('history'), 3);
  });

  test('a large library moves in seconds', () async {
    await database.db.transaction((Transaction txn) async {
      final Batch batch = txn.batch();
      for (int i = 0; i < 10000; i++) {
        batch.execute("INSERT INTO videos (id, title, updated_at) VALUES ('v$i', 't', 1)");
        batch.insert('stashed_rows', <String, Object?>{
          'owner': 'ZN-A',
          'name': 'history',
          'data': '{"video_id":"v$i","position_ms":1,"duration_ms":2,"play_count":1,"watched_at":$i}',
        });
      }
      await batch.commit(noResult: true);
    });
    final Stopwatch watch = Stopwatch()..start();
    await profiles.retireAccounts();
    expect(await count('history'), 10000);
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test('the nickname of the guest and the picture are kept', () async {
    final Uint8List photo = Uint8List.fromList(<int>[1, 2, 3]);
    await note('local_id', 'ZL-AAAA-BBBB');
    await note('welcome', 'later');
    await profiles.save(LocalProfile(name: 'Kim', avatar: 'photo:1', photo: photo));
    final ProfileState state = await ProfileController.load(database.db);
    expect(<Object?>[state.profile.name, state.profile.avatar, state.profile.photo], <Object?>['Kim', 'photo:1', photo]);
    expect(state.welcome, isFalse);
    await profiles.save(const LocalProfile());
    expect((await profiles.load()).photo, isNull);
  });

  test('the saved session of an account is deleted, and nothing beside it', () async {
    final Directory folder = Directory.systemTemp.createTempSync('zentro_session');
    addTearDown(() => folder.deleteSync(recursive: true));
    for (final String name in <String>['account.bin', 'account.bin.new', 'zentro.db']) {
      File('${folder.path}/$name').writeAsStringSync('x');
    }
    await LocalProfiles.forgetSession(folder: folder);
    expect(folder.listSync().map((FileSystemEntity f) => f.uri.pathSegments.last), <String>['zentro.db']);
  }, skip: !Platform.isWindows);
}
