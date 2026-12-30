import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../local/app_folder.dart';
import 'captions.dart';

/// What was found in one video.
class PhraseResult {
  const PhraseResult(this.videoId, this.hits);

  final String videoId;
  final List<CaptionHit> hits;
}

/// The subtitles of watched and saved videos. They are in a file of their own:
/// they can always be loaded again, so they make neither the library nor its
/// backup bigger, and to clear them is to empty that file.
class PhraseStore {
  PhraseStore._(this._db, this.engine);

  final Database _db;

  /// `fts5`, or `fts4` where the system has no newer one: Android brings its
  /// own SQLite, and leaves FTS5 out of it.
  final String engine;

  static Future<PhraseStore> open({String? path, DatabaseFactory? factory}) async {
    final String at = path ?? p.join((await appDataFolder()).path, 'Zentro', 'phrases.db');
    final Database db = await (factory ?? databaseFactory).openDatabase(
      at,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (Database db, int _) async {
          await db.execute('''
            CREATE TABLE captions (
              id INTEGER PRIMARY KEY,
              video_id TEXT NOT NULL UNIQUE,
              language TEXT NOT NULL,
              starts TEXT NOT NULL,
              lines TEXT NOT NULL
            )
          ''');
          await db.execute('CREATE TABLE silent (video_id TEXT PRIMARY KEY)');
          try {
            await db.execute('CREATE VIRTUAL TABLE words USING fts5(text)');
          } on DatabaseException {
            await db.execute('CREATE VIRTUAL TABLE words USING fts4(text, tokenize=unicode61)');
          }
        },
      ),
    );
    final String made = (await db.rawQuery("SELECT sql FROM sqlite_master WHERE name = 'words'")).first['sql']! as String;
    return PhraseStore._(db, made.contains('fts5') ? 'fts5' : 'fts4');
  }

  Future<void> close() => _db.close();

  /// Videos that need not be asked for again, those without subtitles included.
  Future<Set<String>> known() async => <String>{
    for (final Map<String, Object?> row in await _db.rawQuery('SELECT video_id FROM captions UNION SELECT video_id FROM silent'))
      row['video_id']! as String,
  };

  Future<int> count() async => (await _db.rawQuery('SELECT COUNT(*) AS n FROM captions')).first['n']! as int;

  Future<List<Caption>?> captions(String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query('captions', where: 'video_id = ?', whereArgs: <Object?>[videoId]);
    return rows.isEmpty ? null : _read(rows.first);
  }

  static List<Caption> _read(Map<String, Object?> row) {
    final List<int> starts = (jsonDecode(row['starts']! as String) as List<dynamic>).cast<int>();
    final List<String> lines = (row['lines']! as String).split('\n');
    return <Caption>[
      for (int i = 0; i < starts.length && i < lines.length; i++) Caption(Duration(milliseconds: starts[i]), lines[i]),
    ];
  }

  /// Keeps [captions]; an empty list is the knowledge that there are none.
  Future<void> put(String videoId, String language, List<Caption> captions) => _db.transaction((Transaction txn) async {
    await _forget(txn, videoId);
    if (captions.isEmpty) {
      await txn.insert('silent', <String, Object?>{'video_id': videoId});
      return;
    }
    final int id = await txn.insert('captions', <String, Object?>{
      'video_id': videoId,
      'language': language,
      'starts': jsonEncode(<int>[for (final Caption c in captions) c.start.inMilliseconds]),
      'lines': captions.map((Caption c) => c.text.replaceAll('\n', ' ')).join('\n'),
    });
    await txn.rawInsert('INSERT INTO words(rowid, text) VALUES (?, ?)', <Object?>[
      id,
      foldWords(captions.map((Caption c) => c.text).join(' ')),
    ]);
  });

  Future<void> _forget(Transaction txn, String videoId) async {
    await txn.rawDelete('DELETE FROM words WHERE rowid IN (SELECT id FROM captions WHERE video_id = ?)', <Object?>[videoId]);
    await txn.delete('captions', where: 'video_id = ?', whereArgs: <Object?>[videoId]);
    await txn.delete('silent', where: 'video_id = ?', whereArgs: <Object?>[videoId]);
  }

  /// Newest first. [allowed] are the videos that may be named at all.
  Future<List<PhraseResult>> search(String phrase, {required Set<String> allowed, int most = 60}) async {
    // Only letters, digits and spaces are left, so nothing in it is an operator.
    final String words = foldWords(phrase).trim();
    if (words.isEmpty) return const <PhraseResult>[];
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT c.* FROM words JOIN captions c ON c.id = words.rowid WHERE words MATCH ? ORDER BY c.id DESC LIMIT 400',
      <Object?>[engine == 'fts5' ? '"$words" *' : '"$words*"'],
    );
    final List<PhraseResult> found = <PhraseResult>[];
    for (final Map<String, Object?> row in rows) {
      final String id = row['video_id']! as String;
      if (!allowed.contains(id)) continue;
      final List<CaptionHit> hits = findPhrase(_read(row), phrase, most: 20);
      if (hits.isNotEmpty) found.add(PhraseResult(id, hits));
      if (found.length == most) break;
    }
    return found;
  }

  /// Forgets everything but [videos].
  Future<void> keepOnly(Set<String> videos) async {
    final Set<String> gone = (await known()).difference(videos);
    if (gone.isEmpty) return;
    await _db.transaction((Transaction txn) async {
      for (final String id in gone) {
        await _forget(txn, id);
      }
    });
    await _db.execute('VACUUM');
  }

  Future<void> clear() => keepOnly(const <String>{});

  Future<int> sizeBytes() async {
    final File file = File(_db.path);
    return await file.exists() ? file.length() : 0;
  }
}
