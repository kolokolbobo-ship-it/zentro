import 'package:sqflite/sqflite.dart';

import '../../youtube/models.dart';
import 'video_dao.dart';

/// The videos that play next, in order. Not the downloads: those have a queue
/// of their own.
class QueueDao {
  QueueDao(this._db, this._videos);

  final Database _db;
  final VideoDao _videos;

  Future<List<Video>> all() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('''
      SELECT v.* FROM play_queue q JOIN videos v ON v.id = q.video_id ORDER BY q.position
    ''');
    return rows.map(Video.fromDb).toList();
  }

  /// Makes sure [videos] can be pointed at. What is already known about a video
  /// stays: a list often knows less than the page of the video.
  Future<void> know(Iterable<Video> videos) async {
    final List<Video> unknown = <Video>[
      for (final Video v in videos)
        if (!await _videos.exists(v.id)) v,
    ];
    await _videos.upsertAll(unknown);
  }

  Future<void> save(List<String> ids) => _db.transaction((Transaction txn) async {
    final Batch batch = txn.batch()..delete('play_queue');
    for (final (int i, String id) in ids.indexed) {
      batch.insert('play_queue', <String, Object?>{'video_id': id, 'position': i});
    }
    await batch.commit(noResult: true);
  });
}
