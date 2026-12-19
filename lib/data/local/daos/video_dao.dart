import 'package:sqflite/sqflite.dart';

import '../../youtube/models.dart';

class VideoDao {
  VideoDao(this._db);

  final Database _db;

  /// Insert, then update. Not `ON CONFLICT … DO UPDATE`: Android 10 ships
  /// SQLite 3.22, which does not have it. Not `REPLACE` either: it deletes
  /// the row first and would cascade to history, likes and playlists.
  static void _upsert(Batch batch, Video video) {
    final Map<String, Object?> row = video.toDb();
    batch.insert('videos', row, conflictAlgorithm: ConflictAlgorithm.ignore);
    batch.update('videos', row, where: 'id = ?', whereArgs: <Object?>[video.id]);
  }

  Future<void> upsert(Video video) async {
    if (video.id.isEmpty) return;
    await upsertAll(<Video>[video]);
  }

  Future<void> upsertAll(Iterable<Video> videos) async {
    final List<Video> valid = videos.where((Video value) => value.id.isNotEmpty).toList(growable: false);
    if (valid.isEmpty) return;
    await _db.transaction((Transaction txn) async {
      final Batch batch = txn.batch();
      for (final Video video in valid) {
        _upsert(batch, video);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Video?> get(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'videos',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : Video.fromDb(rows.first);
  }

  Future<List<Video>> getMany(List<String> ids) async {
    if (ids.isEmpty) return const <Video>[];
    final List<String> unique = ids.toSet().toList(growable: false);
    final String placeholders = List<String>.filled(unique.length, '?').join(',');
    final List<Map<String, Object?>> rows = await _db.query(
      'videos',
      where: 'id IN ($placeholders)',
      whereArgs: unique,
    );
    final Map<String, Video> byId = <String, Video>{
      for (final Map<String, Object?> row in rows) (row['id'] as String): Video.fromDb(row),
    };
    return <Video>[
      for (final String id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }

  Future<bool> exists(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'videos',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> recordWatchStart(Video video, {Duration position = Duration.zero}) async {
    await upsert(video);
    final int now = DateTime.now().millisecondsSinceEpoch;
    final int positionMs = position.inMilliseconds;
    final int durationMs = video.duration.inMilliseconds;
    await _db.transaction((Transaction txn) async {
      final int updated = await txn.rawUpdate(
        '''
        UPDATE history SET
          position_ms = ?, duration_ms = MAX(duration_ms, ?), play_count = play_count + 1, watched_at = ?
        WHERE video_id = ?
        ''',
        <Object?>[positionMs, durationMs, now, video.id],
      );
      if (updated > 0) return;
      await txn.insert('history', <String, Object?>{
        'video_id': video.id,
        'position_ms': positionMs,
        'duration_ms': durationMs,
        'watched_at': now,
      });
    });
  }

  Future<void> updateProgress(
    String videoId,
    Duration position,
    Duration duration,
  ) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final int updated = await _db.rawUpdate(
      '''
      UPDATE history
      SET position_ms = ?, duration_ms = MAX(duration_ms, ?), watched_at = ?
      WHERE video_id = ?
      ''',
      <Object?>[position.inMilliseconds, duration.inMilliseconds, now, videoId],
    );
    if (updated == 0) {
      await _db.rawInsert(
        '''
        INSERT OR IGNORE INTO history (video_id, position_ms, duration_ms, watched_at)
        VALUES (?, ?, ?, ?)
        ''',
        <Object?>[videoId, position.inMilliseconds, duration.inMilliseconds, now],
      );
    }
  }

  Future<Duration?> resumePosition(String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'history',
      columns: <String>['position_ms', 'duration_ms'],
      where: 'video_id = ?',
      whereArgs: <Object?>[videoId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final int position = (rows.first['position_ms'] as int?) ?? 0;
    final int duration = (rows.first['duration_ms'] as int?) ?? 0;
    if (position < 5000) return null;
    if (duration > 0 && position > duration * 0.95) return null;
    return Duration(milliseconds: position);
  }

  Future<List<HistoryEntry>> history({int limit = 100, int offset = 0}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.*, h.position_ms, h.duration_ms, h.play_count, h.watched_at
      FROM history h
      JOIN videos v ON v.id = h.video_id
      ORDER BY h.watched_at DESC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[limit, offset],
    );
    return rows.map(_historyFromRow).toList(growable: false);
  }

  Future<List<HistoryEntry>> continueWatching({int limit = 12}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.*, h.position_ms, h.duration_ms, h.play_count, h.watched_at
      FROM history h
      JOIN videos v ON v.id = h.video_id
      WHERE h.position_ms >= 10000
        AND (h.duration_ms = 0 OR h.position_ms < h.duration_ms * 0.95)
      ORDER BY h.watched_at DESC
      LIMIT ?
      ''',
      <Object?>[limit],
    );
    return rows.map(_historyFromRow).toList(growable: false);
  }

  HistoryEntry _historyFromRow(Map<String, Object?> row) {
    return HistoryEntry(
      video: Video.fromDb(row),
      position: Duration(milliseconds: (row['position_ms'] as int?) ?? 0),
      duration: Duration(milliseconds: (row['duration_ms'] as int?) ?? 0),
      playCount: (row['play_count'] as int?) ?? 1,
      watchedAt: DateTime.fromMillisecondsSinceEpoch((row['watched_at'] as int?) ?? 0),
    );
  }

  Future<void> removeHistory(String videoId) async {
    await _db.delete('history', where: 'video_id = ?', whereArgs: <Object?>[videoId]);
  }

  Future<void> clearHistory() async {
    await _db.delete('history');
  }

  Future<Set<String>> watchedIds() async {
    final List<Map<String, Object?>> rows = await _db.query('history', columns: <String>['video_id']);
    return rows.map((Map<String, Object?> row) => row['video_id'] as String).toSet();
  }

  Future<int> historyCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM history');
    return Sqflite.firstIntValue(rows) ?? 0;
  }
}
