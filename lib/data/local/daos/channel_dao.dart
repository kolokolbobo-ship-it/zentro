import 'package:sqflite/sqflite.dart';

import '../../youtube/models.dart';

class ChannelDao {
  ChannelDao(this._db);

  final Database _db;

  Future<void> upsert(Channel channel) async {
    if (channel.id.isEmpty) return;
    final Map<String, Object?> row = channel.toDb();
    await _db.rawInsert(
      '''
      INSERT INTO channels (
        id, title, description, avatar_url, banner_url, subscriber_count,
        video_count, uploads_playlist_id, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        description = excluded.description,
        avatar_url = excluded.avatar_url,
        banner_url = excluded.banner_url,
        subscriber_count = excluded.subscriber_count,
        video_count = excluded.video_count,
        uploads_playlist_id = excluded.uploads_playlist_id,
        updated_at = excluded.updated_at
      ''',
      <Object?>[
        row['id'],
        row['title'],
        row['description'],
        row['avatar_url'],
        row['banner_url'],
        row['subscriber_count'],
        row['video_count'],
        row['uploads_playlist_id'],
        row['updated_at'],
      ],
    );
  }

  Future<Channel?> get(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'channels',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : Channel.fromDb(rows.first);
  }
}
