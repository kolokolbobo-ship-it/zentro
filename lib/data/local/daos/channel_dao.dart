import 'package:sqflite/sqflite.dart';

import '../../youtube/models.dart';

class ChannelDao {
  ChannelDao(this._db);

  final Database _db;

  Future<void> upsert(Channel channel) async {
    if (channel.id.isEmpty) return;
    final Map<String, Object?> row = channel.toDb();
    // Not `ON CONFLICT … DO UPDATE`: Android 10 ships SQLite 3.22 without it.
    // Not `REPLACE` either: it would delete the row and cascade to subscriptions.
    await _db.transaction((Transaction txn) async {
      final int updated = await txn.update('channels', row, where: 'id = ?', whereArgs: <Object?>[channel.id]);
      if (updated == 0) await txn.insert('channels', row);
    });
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
