import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../library_import/import_control.dart';
import '../local/app_folder.dart';
import '../local/daos/library_dao.dart';
import '../local/library_writer.dart';

/// Who uses Zentro on this device: a nickname and a picture, known to nobody
/// else.
@immutable
class LocalProfile {
  const LocalProfile({this.name = '', this.avatar = '', this.photo});

  final String name;

  /// Empty, `preset:<n>` or `photo:<hash>`.
  final String avatar;
  final Uint8List? photo;
}

/// The profile, and the end of the accounts that older versions had.
///
/// A library could belong to an account, and others waited in `stashed_rows`
/// for their owners to sign in. Nobody can sign in any more, so
/// [retireAccounts] brings all of them into the one library of this device.
class LocalProfiles {
  LocalProfiles(this._db);

  final Database _db;

  // ---- the profile ----

  Future<LocalProfile> load() async {
    final String? photo = await _note('local_photo', _db);
    return LocalProfile(
      name: await _note('local_name', _db) ?? '',
      avatar: await _note('local_avatar', _db) ?? '',
      photo: photo == null ? null : base64Decode(photo),
    );
  }

  Future<void> save(LocalProfile profile) => _db.transaction((Transaction txn) async {
    final Uint8List? photo = profile.photo;
    await _setNote('local_name', profile.name, txn);
    await _setNote('local_avatar', profile.avatar, txn);
    await _setNote('local_photo', photo == null ? '' : base64Encode(photo), txn);
  });

  Future<bool> welcomed() async => await _note('welcome', _db) != null;
  Future<void> setWelcomed() => _setNote('welcome', 'done', _db);

  Future<String?> _note(String key, DatabaseExecutor db) async {
    final List<Map<String, Object?>> rows = await db.query(
      'account_state',
      where: 'key = ?',
      whereArgs: <Object?>[key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> _setNote(String key, String value, DatabaseExecutor db) => value.isEmpty
      ? db.delete('account_state', where: 'key = ?', whereArgs: <Object?>[key])
      : db.insert('account_state', <String, Object?>{
          'key': key,
          'value': value,
        }, conflictAlgorithm: ConflictAlgorithm.replace);

  // ---- the accounts of older versions ----

  static const List<String> _kept = <String>['local_name', 'local_avatar', 'local_photo', 'welcome'];

  /// Adds every library that waits for an account to the one in use, and
  /// forgets the accounts. One transaction: it happens whole or not at all.
  Future<void> retireAccounts() => _db.transaction((Transaction txn) async {
    final bool waiting = (await txn.query(
      'sqlite_master',
      where: "type = 'table' AND name = 'stashed_rows'",
    )).isNotEmpty;
    if (waiting) {
      for (final Map<String, Object?> row in await txn.rawQuery(
        'SELECT owner FROM stashed_rows GROUP BY owner ORDER BY MIN(id)',
      )) {
        await _merge(txn, row['owner']! as String);
      }
      await txn.execute('DROP TABLE stashed_rows');
    }
    // Whoever had an account chooses a nickname once.
    if (await _note('owner', txn) != null && await _note('local_name', txn) == null) {
      await _setNote('welcome', '', txn);
    }
    await txn.delete(
      'account_state',
      where: 'key NOT IN (${List<String>.filled(_kept.length, '?').join(', ')})',
      whereArgs: _kept,
    );
  });

  /// Deletes the saved session of an account. On Android MainActivity does it.
  static Future<void> forgetSession({Directory? folder}) async {
    if (!Platform.isWindows) return;
    final String base = folder?.path ?? p.join((await appDataFolder()).path, 'Zentro');
    for (final String name in const <String>['account.bin', 'account.bin.new']) {
      final File file = File(p.join(base, name));
      if (await file.exists()) await file.delete();
    }
  }

  /// Takes [owner]'s rows off the shelf into the library in use. Nothing in
  /// use is overwritten; what is on both sides is there once.
  Future<void> _merge(Transaction txn, String owner) async {
    final Map<String, List<Map<String, dynamic>>> rows = <String, List<Map<String, dynamic>>>{};
    for (final Map<String, Object?> r in await txn.query(
      'stashed_rows',
      where: 'owner = ?',
      whereArgs: <Object?>[owner],
      orderBy: 'id',
    )) {
      (rows[r['name']! as String] ??= <Map<String, dynamic>>[]).add(
        jsonDecode(r['data']! as String) as Map<String, dynamic>,
      );
    }
    if (rows.isEmpty) return;
    List<Map<String, dynamic>> of(String name) => rows[name] ?? const <Map<String, dynamic>>[];

    final LibraryWriter writer = LibraryWriter(txn, cancel: ImportCancelToken());
    await writer.history(<HistoryRow>[
      for (final Map<String, dynamic> h in of('history'))
        HistoryRow(
          videoId: h['video_id'] as String,
          watchedAt: h['watched_at'] as int,
          playCount: h['play_count'] as int,
          positionMs: h['position_ms'] as int,
          durationMs: h['duration_ms'] as int,
        ),
    ]);
    for (final MarkTable table in MarkTable.values) {
      await writer.marks(table, <(String, int)>[
        for (final Map<String, dynamic> m in of(table.name)) (m[table.idColumn] as String, m[table.timeColumn] as int),
      ]);
    }
    await writer.searches(<SearchRow>[
      for (final Map<String, dynamic> s in of('search_history'))
        SearchRow(query: s['query'] as String, count: s['use_count'] as int, lastUsedAt: s['last_used_at'] as int),
    ]);
    await _mergePlaylists(txn, writer, of('playlists'), <Map<String, dynamic>>[
      ...of('playlist_items'),
      ...of('watch_later'),
    ]);

    final Batch batch = txn.batch();
    for (final String table in const <String>[
      'interest_seeds', 'blocked_categories', 'dismissed_videos', 'settings', //
    ]) {
      for (final Map<String, dynamic> row in of(table)) {
        batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    await batch.commit(noResult: true);
  }

  /// A playlist joins the one with the same id, or else the one with the same
  /// name: two called "Music" are one to the person who made them.
  Future<void> _mergePlaylists(
    Transaction txn,
    LibraryWriter writer,
    List<Map<String, dynamic>> playlists,
    List<Map<String, dynamic>> items,
  ) async {
    String plain(Object? name) => '$name'.trim().toLowerCase();
    // As it was before: two of the same name on one side stay two.
    final Set<String> ids = <String>{};
    final Map<String, String> byName = <String, String>{};
    for (final Map<String, Object?> p in await txn.query('playlists')) {
      ids.add(p['id']! as String);
      if (p['is_system'] == 0) byName.putIfAbsent(plain(p['name']), () => p['id']! as String);
    }
    items.sort((Map<String, dynamic> a, Map<String, dynamic> b) => (a['position'] as int).compareTo(b['position'] as int));
    Future<void> fill(String from, Map<String, dynamic> into) => writer.playlist(
      id: into['id'] as String,
      name: into['name'] as String,
      items: <(String, int)>[
        for (final Map<String, dynamic> i in items)
          if (i['playlist_id'] == from) (i['video_id'] as String, i['added_at'] as int),
      ],
    );
    for (final Map<String, dynamic> p in playlists) {
      final String id = p['id'] as String;
      final String target = ids.contains(id) ? id : byName[plain(p['name'])] ?? id;
      if (target == id) await txn.insert('playlists', p, conflictAlgorithm: ConflictAlgorithm.ignore);
      await fill(id, <String, dynamic>{'id': target, 'name': p['name']});
    }
    await fill(LibraryDao.watchLaterId, <String, dynamic>{'id': LibraryDao.watchLaterId, 'name': 'Watch later'});
  }
}
