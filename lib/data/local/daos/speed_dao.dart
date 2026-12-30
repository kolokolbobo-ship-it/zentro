import 'package:sqflite/sqflite.dart';

/// The playback speed chosen for each channel.
class SpeedDao {
  SpeedDao(this._db);

  final Database _db;

  static const String _table = 'channel_speeds';

  Future<double?> of(String channelId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      _table,
      columns: <String>['rate'],
      where: 'channel_id = ?',
      whereArgs: <Object?>[channelId],
    );
    return rows.isEmpty ? null : (rows.first['rate'] as num?)?.toDouble();
  }

  Future<void> remember(String channelId, double rate) => _db.insert(
    _table,
    <String, Object?>{
      'channel_id': channelId,
      'rate': rate,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> forget(String channelId) =>
      _db.delete(_table, where: 'channel_id = ?', whereArgs: <Object?>[channelId]);
}
